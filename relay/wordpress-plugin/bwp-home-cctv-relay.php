<?php
/**
 * Plugin Name: BWP Home CCTV Telegram Relay
 * Description: Telegram relay for the Home CCTV TV app (for networks where Telegram is blocked) and a password-protected online camera page at /cctv.
 * Version:     1.1.0
 * Author:      BWP Experts
 * Author URI:  https://bwpexperts.com
 * License:     GPL2
 * Requires PHP: 7.3
 */

if ( ! defined( 'ABSPATH' ) ) {
	exit;
}

define( 'HCCTV_RELAY_NS', 'hcctv/v1' );

/* ------------------------------------------------------------------ REST routes */

add_action( 'rest_api_init', function () {
	// Relay: /wp-json/hcctv/v1/tg/bot<TOKEN>/<method>  and  /tg/file/bot<TOKEN>/<path>
	register_rest_route( HCCTV_RELAY_NS, '/tg/(?P<path>.+)', array(
		'methods'             => array( 'GET', 'POST' ),
		'callback'            => 'hcctv_relay_handle',
		'permission_callback' => '__return_true',
	) );
	// Online view: TV asks if someone is watching, uploads pictures; the page reads them
	register_rest_route( HCCTV_RELAY_NS, '/cam/wanted', array(
		'methods' => 'GET', 'callback' => 'hcctv_cam_wanted', 'permission_callback' => '__return_true',
	) );
	register_rest_route( HCCTV_RELAY_NS, '/cam/upload', array(
		'methods' => 'POST', 'callback' => 'hcctv_cam_upload', 'permission_callback' => '__return_true',
	) );
	register_rest_route( HCCTV_RELAY_NS, '/cam/list', array(
		'methods' => 'GET', 'callback' => 'hcctv_cam_list', 'permission_callback' => '__return_true',
	) );
	register_rest_route( HCCTV_RELAY_NS, '/cam/img', array(
		'methods' => 'GET', 'callback' => 'hcctv_cam_img', 'permission_callback' => '__return_true',
	) );
	// Health check you can open in a browser
	register_rest_route( HCCTV_RELAY_NS, '/status', array(
		'methods'             => 'GET',
		'callback'            => 'hcctv_relay_status',
		'permission_callback' => '__return_true',
	) );
} );

/** True when the path is a Telegram Bot API path for an allowed bot. */
function hcctv_relay_allowed( $path ) {
	if ( ! preg_match( '#^(?:file/)?bot(\d+):[A-Za-z0-9_-]+/#', $path, $m ) ) {
		return false;
	}
	$allowed = trim( (string) get_option( 'hcctv_relay_bots', '' ) );
	if ( '' === $allowed ) {
		return true;
	}
	$ids = array_filter( array_map( 'trim', explode( ',', $allowed ) ) );
	return in_array( $m[1], $ids, true );
}

function hcctv_relay_reach_telegram() {
	$r = wp_remote_get( 'https://api.telegram.org/', array( 'timeout' => 10 ) );
	if ( is_wp_error( $r ) ) {
		return $r->get_error_message();
	}
	return true;
}

function hcctv_relay_status() {
	$ok = hcctv_relay_reach_telegram();
	nocache_headers();
	return new WP_REST_Response( array(
		'relay'    => 'Home CCTV relay is running.',
		'telegram' => ( true === $ok ) ? 'This server can reach Telegram.' : 'This server cannot reach Telegram: ' . $ok,
		'address'  => rest_url( HCCTV_RELAY_NS . '/tg' ),
	), 200 );
}

function hcctv_relay_handle( WP_REST_Request $req ) {
	$path = ltrim( (string) $req['path'], '/' );
	if ( ! hcctv_relay_allowed( $path ) ) {
		return new WP_REST_Response( array( 'ok' => false, 'description' => 'Not allowed by the relay' ), 403 );
	}
	@set_time_limit( 120 );

	$query = $_GET; // phpcs:ignore WordPress.Security.NonceVerification
	unset( $query['rest_route'] );
	$url    = 'https://api.telegram.org/' . $path . ( $query ? '?' . http_build_query( $query ) : '' );
	$method = $req->get_method();
	$args   = array(
		'method'      => $method,
		'timeout'     => 90,
		'redirection' => 3,
		'headers'     => array(),
	);

	if ( 'POST' === $method ) {
		$ct = (string) $req->get_header( 'content_type' );
		if ( false !== stripos( $ct, 'multipart/form-data' ) ) {
			// PHP has already split the upload into $_POST / $_FILES: build it again for Telegram.
			$boundary = 'hcctv' . wp_generate_password( 20, false );
			$body     = '';
			foreach ( $_POST as $k => $v ) { // phpcs:ignore WordPress.Security.NonceVerification
				if ( is_array( $v ) ) {
					continue;
				}
				$body .= "--$boundary\r\nContent-Disposition: form-data; name=\"" . $k . "\"\r\n\r\n" . wp_unslash( $v ) . "\r\n";
			}
			foreach ( $_FILES as $k => $f ) {
				if ( empty( $f['tmp_name'] ) || ! is_uploaded_file( $f['tmp_name'] ) ) {
					continue;
				}
				$name  = basename( (string) $f['name'] );
				$type  = ! empty( $f['type'] ) ? $f['type'] : 'application/octet-stream';
				$body .= "--$boundary\r\nContent-Disposition: form-data; name=\"" . $k . "\"; filename=\"" . $name . "\"\r\n" .
					"Content-Type: " . $type . "\r\n\r\n" . file_get_contents( $f['tmp_name'] ) . "\r\n";
			}
			$body                            .= "--$boundary--\r\n";
			$args['headers']['Content-Type'] = 'multipart/form-data; boundary=' . $boundary;
			$args['body']                    = $body;
		} else {
			$args['headers']['Content-Type'] = $ct ? $ct : 'application/x-www-form-urlencoded';
			$args['body']                    = $req->get_body();
		}
	}

	$r = wp_remote_request( $url, $args );
	if ( is_wp_error( $r ) ) {
		return new WP_REST_Response( array( 'ok' => false, 'description' => 'Relay could not reach Telegram: ' . $r->get_error_message() ), 502 );
	}

	$code = (int) wp_remote_retrieve_response_code( $r );
	$type = wp_remote_retrieve_header( $r, 'content-type' );
	nocache_headers();
	status_header( $code ? $code : 502 );
	header( 'Content-Type: ' . ( $type ? $type : 'application/json' ) );
	echo wp_remote_retrieve_body( $r ); // phpcs:ignore WordPress.Security.EscapeOutput
	exit;
}

/* ------------------------------------------------------------------ online view */

/** Private folder for the latest camera pictures (not listable, not directly reachable). */
function hcctv_dir() {
	$sub = get_option( 'hcctv_dir_name' );
	if ( ! $sub ) {
		$sub = 'hcctv-live-' . wp_generate_password( 12, false );
		update_option( 'hcctv_dir_name', $sub, false );
	}
	$up  = wp_upload_dir();
	$dir = trailingslashit( $up['basedir'] ) . $sub;
	if ( ! is_dir( $dir ) ) {
		wp_mkdir_p( $dir );
		@file_put_contents( $dir . '/index.php', '<?php // Silence.' );
		@file_put_contents( $dir . '/.htaccess', "Require all denied\nDeny from all\n" );
	}
	return $dir;
}

function hcctv_upload_key() {
	$k = get_option( 'hcctv_upload_key' );
	if ( ! $k ) {
		$k = wp_generate_password( 32, false );
		update_option( 'hcctv_upload_key', $k, false );
	}
	return $k;
}

function hcctv_key_ok() {
	$k = isset( $_GET['key'] ) ? (string) wp_unslash( $_GET['key'] ) : ''; // phpcs:ignore
	return '' !== $k && hash_equals( hcctv_upload_key(), $k );
}

/** Cookie token for the viewer; changes when the password changes. */
function hcctv_view_token() {
	$hash = (string) get_option( 'hcctv_view_pass', '' );
	if ( '' === $hash ) {
		return '';
	}
	return hash_hmac( 'sha256', 'hcctv-view|' . $hash, wp_salt( 'auth' ) );
}

function hcctv_viewer_ok() {
	$t = hcctv_view_token();
	return '' !== $t && isset( $_COOKIE['hcctv_view'] ) && hash_equals( $t, (string) $_COOKIE['hcctv_view'] );
}

function hcctv_touch_viewing() {
	@touch( hcctv_dir() . '/viewing' );
}

function hcctv_cam_wanted() {
	if ( ! hcctv_key_ok() ) {
		return new WP_REST_Response( array( 'active' => false, 'error' => 'bad key' ), 403 );
	}
	$f = hcctv_dir() . '/viewing';
	clearstatcache( true, $f );
	$active = file_exists( $f ) && ( time() - filemtime( $f ) ) < 25;
	nocache_headers();
	return new WP_REST_Response( array( 'active' => $active ), 200 );
}

function hcctv_cam_upload( WP_REST_Request $req ) {
	if ( ! hcctv_key_ok() ) {
		return new WP_REST_Response( array( 'ok' => false ), 403 );
	}
	$cam   = max( 0, min( 63, (int) $req->get_param( 'cam' ) ) );
	$total = max( 0, min( 64, (int) $req->get_param( 'total' ) ) );
	$name  = sanitize_text_field( (string) $req->get_param( 'name' ) );
	$body  = $req->get_body();
	if ( strlen( $body ) < 500 || strlen( $body ) > 4 * 1024 * 1024 || "\xFF\xD8" !== substr( $body, 0, 2 ) ) {
		return new WP_REST_Response( array( 'ok' => false, 'error' => 'not a jpeg' ), 400 );
	}
	$dir = hcctv_dir();
	$tmp = $dir . '/cam' . $cam . '.tmp';
	file_put_contents( $tmp, $body );
	@rename( $tmp, $dir . '/cam' . $cam . '.jpg' );
	$meta_file = $dir . '/cams.json';
	$meta      = file_exists( $meta_file ) ? json_decode( (string) file_get_contents( $meta_file ), true ) : array();
	if ( ! is_array( $meta ) ) {
		$meta = array();
	}
	$meta['total']            = $total;
	$meta['cams'][ $cam ]     = array( 'name' => $name, 't' => time() );
	$meta['updated']          = time();
	file_put_contents( $meta_file, wp_json_encode( $meta ) );
	return new WP_REST_Response( array( 'ok' => true ), 200 );
}

function hcctv_cam_list() {
	if ( ! hcctv_viewer_ok() ) {
		return new WP_REST_Response( array( 'error' => 'login' ), 401 );
	}
	hcctv_touch_viewing();
	$f    = hcctv_dir() . '/cams.json';
	$meta = file_exists( $f ) ? json_decode( (string) file_get_contents( $f ), true ) : array();
	$out  = array();
	if ( is_array( $meta ) && ! empty( $meta['cams'] ) ) {
		foreach ( $meta['cams'] as $i => $c ) {
			$out[] = array( 'cam' => (int) $i, 'name' => $c['name'], 'age' => time() - (int) $c['t'] );
		}
	}
	usort( $out, function ( $a, $b ) { return $a['cam'] - $b['cam']; } );
	nocache_headers();
	return new WP_REST_Response( array( 'cams' => $out, 'now' => time() ), 200 );
}

function hcctv_cam_img( WP_REST_Request $req ) {
	if ( ! hcctv_viewer_ok() ) {
		return new WP_REST_Response( array( 'error' => 'login' ), 401 );
	}
	hcctv_touch_viewing();
	$cam = max( 0, min( 63, (int) $req->get_param( 'cam' ) ) );
	$f   = hcctv_dir() . '/cam' . $cam . '.jpg';
	nocache_headers();
	if ( ! file_exists( $f ) ) {
		status_header( 404 );
		exit;
	}
	header( 'Content-Type: image/jpeg' );
	header( 'Content-Length: ' . filesize( $f ) );
	readfile( $f );
	exit;
}

/* /cctv page */
add_action( 'init', function () {
	add_rewrite_rule( '^cctv/?$', 'index.php?hcctv_view=1', 'top' );
} );
add_filter( 'query_vars', function ( $v ) {
	$v[] = 'hcctv_view';
	return $v;
} );
register_activation_hook( __FILE__, function () {
	add_rewrite_rule( '^cctv/?$', 'index.php?hcctv_view=1', 'top' );
	flush_rewrite_rules();
} );
add_action( 'admin_init', function () {
	// plugin updated by uploading the zip again: make sure /cctv works
	if ( '1.1' !== get_option( 'hcctv_rw_version' ) ) {
		flush_rewrite_rules();
		update_option( 'hcctv_rw_version', '1.1' );
	}
} );

add_action( 'template_redirect', function () {
	if ( ! get_query_var( 'hcctv_view' ) ) {
		return;
	}
	nocache_headers();
	header( 'X-Robots-Tag: noindex, nofollow' );
	$error = '';
	if ( 'POST' === $_SERVER['REQUEST_METHOD'] && isset( $_POST['hcctv_pass'] ) ) { // phpcs:ignore
		$hash = (string) get_option( 'hcctv_view_pass', '' );
		if ( '' !== $hash && wp_check_password( (string) wp_unslash( $_POST['hcctv_pass'] ), $hash ) ) { // phpcs:ignore
			setcookie( 'hcctv_view', hcctv_view_token(), array(
				'expires'  => time() + 30 * DAY_IN_SECONDS,
				'path'     => '/',
				'secure'   => is_ssl(),
				'httponly' => true,
				'samesite' => 'Lax',
			) );
			wp_safe_redirect( home_url( '/cctv/' ) );
			exit;
		}
		$error = '' === $hash ? 'No password set yet (WordPress › Settings › Home CCTV Relay).' : 'Wrong password';
	}
	if ( isset( $_GET['logout'] ) ) { // phpcs:ignore
		setcookie( 'hcctv_view', '', time() - 3600, '/' );
		wp_safe_redirect( home_url( '/cctv/' ) );
		exit;
	}
	hcctv_render_page( hcctv_viewer_ok(), $error );
	exit;
} );

function hcctv_render_page( $ok, $error ) {
	$api = esc_url_raw( rest_url( HCCTV_RELAY_NS . '/cam' ) );
	?><!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex,nofollow"><title>Home CCTV · Live</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#07090c;color:#e8edf3;font:15px/1.4 system-ui,-apple-system,Segoe UI,Roboto,sans-serif}
header{display:flex;align-items:center;gap:12px;padding:12px 16px;border-bottom:1px solid #1a2230;flex-wrap:wrap}
header b{font-size:18px}.pill{border:1px solid #1f2733;border-radius:999px;padding:3px 10px;color:#9aa6b5;font-size:13px}
header a{margin-left:auto;color:#7cc4ff;text-decoration:none}
.grid{display:grid;gap:8px;padding:10px;grid-template-columns:repeat(auto-fill,minmax(300px,1fr))}
.tile{position:relative;background:#111a24;border:1px solid #1a2230;border-radius:10px;overflow:hidden;aspect-ratio:16/9;cursor:pointer}
.tile img{width:100%;height:100%;object-fit:cover;display:block}
.tag{position:absolute;left:8px;bottom:8px;background:rgba(0,0,0,.6);padding:3px 8px;border-radius:6px;font-weight:600;font-size:13px}
.age{position:absolute;right:8px;top:8px;background:#dc2626;color:#fff;font-size:11px;font-weight:700;padding:2px 7px;border-radius:4px}
.age.ok{background:#16a34a}.msg{padding:40px 16px;text-align:center;color:#9aa6b5}
.full{position:fixed;inset:0;background:#000;display:none;z-index:9;align-items:center;justify-content:center}
.full img{max-width:100%;max-height:100%}.full .tag{left:16px;bottom:16px;font-size:16px}
.close{position:absolute;top:14px;right:14px;background:#1d2a3a;color:#fff;border:0;border-radius:8px;padding:10px 16px;font-size:15px}
form{max-width:340px;margin:12vh auto;padding:24px;background:#111a24;border:1px solid #1a2230;border-radius:14px}
input{width:100%;padding:12px;margin:10px 0;border-radius:8px;border:1px solid #2a3648;background:#07090c;color:#fff;font-size:16px}
button.go{width:100%;padding:12px;border:0;border-radius:8px;background:#3b9cff;color:#fff;font-size:16px;font-weight:600}
.err{color:#f87171}
</style></head><body>
<?php if ( ! $ok ) : ?>
<form method="post"><b style="font-size:20px">Home CCTV</b><p style="color:#9aa6b5;margin:6px 0 0">Enter the viewing password</p>
<input type="password" name="hcctv_pass" autofocus autocomplete="current-password" aria-label="Password">
<?php if ( $error ) : ?><p class="err"><?php echo esc_html( $error ); ?></p><?php endif; ?>
<button class="go" type="submit">Open cameras</button></form>
<?php else : ?>
<header><b>Home CCTV</b><span class="pill" id="st">Connecting to the TV…</span><a href="?logout=1">Log out</a></header>
<div class="grid" id="grid"></div><div class="msg" id="msg">Waiting for the first pictures from the TV (the Home CCTV app must be open on the TV)…</div>
<div class="full" id="full"><img id="fimg" alt=""><span class="tag" id="ftag"></span><button class="close" id="fclose">✕ Close</button></div>
<script>
(function(){
 var API=<?php echo wp_json_encode( $api ); ?>, grid=document.getElementById('grid'), msg=document.getElementById('msg'), st=document.getElementById('st'), tiles={}, fullCam=-1;
 function src(c){return API+'/img?cam='+c+'&t='+Date.now();}
 function loop(img,c){img.onload=img.onerror=function(){setTimeout(function(){if(document.hidden)return loop(img,c);img.src=src(c);},700);};img.src=src(c);}
 function list(){fetch(API+'/list?t='+Date.now(),{credentials:'same-origin'}).then(function(r){if(r.status==401){location.reload();return null;}return r.json();}).then(function(d){
  if(!d)return; var cams=d.cams||[]; msg.style.display=cams.length?'none':'block';
  var fresh=cams.filter(function(c){return c.age<15;}).length;
  st.textContent=cams.length?(fresh?('Live · '+fresh+' / '+cams.length+' cameras updating'):'TV not sending (app closed?)'):'Waiting for the TV…';
  cams.forEach(function(c){var t=tiles[c.cam];
   if(!t){t=document.createElement('div');t.className='tile';t.innerHTML='<img alt=""><span class="tag"></span><span class="age"></span>';
    t.onclick=function(){openFull(c.cam,t.querySelector('.tag').textContent);};grid.appendChild(t);tiles[c.cam]=t;loop(t.querySelector('img'),c.cam);}
   t.querySelector('.tag').textContent=c.name; var a=t.querySelector('.age'); a.textContent=c.age<15?'LIVE':(c.age+'s ago'); a.className='age'+(c.age<15?' ok':'');});
 }).catch(function(){st.textContent='Connection problem, retrying…';});}
 function openFull(c,name){fullCam=c;document.getElementById('ftag').textContent=name;document.getElementById('full').style.display='flex';var im=document.getElementById('fimg');loop(im,c);}
 document.getElementById('fclose').onclick=function(){document.getElementById('full').style.display='none';var im=document.getElementById('fimg');im.onload=im.onerror=null;im.src='';fullCam=-1;};
 list();setInterval(list,3000);
})();
</script>
<?php endif; ?>
</body></html>
	<?php
}

/* ------------------------------------------------------------------ settings page */

add_action( 'admin_menu', function () {
	add_options_page( 'Home CCTV Relay', 'Home CCTV Relay', 'manage_options', 'hcctv-relay', 'hcctv_relay_page' );
} );

add_action( 'admin_init', function () {
	register_setting( 'hcctv_view', 'hcctv_view_pass', array(
		'type'              => 'string',
		'sanitize_callback' => function ( $v ) {
			$v = trim( (string) $v );
			// empty = keep the current password
			return '' === $v ? (string) get_option( 'hcctv_view_pass', '' ) : wp_hash_password( $v );
		},
		'default'           => '',
	) );
	if ( isset( $_GET['hcctv_newkey'] ) && current_user_can( 'manage_options' ) && check_admin_referer( 'hcctv_newkey' ) ) {
		update_option( 'hcctv_upload_key', wp_generate_password( 32, false ), false );
		wp_safe_redirect( admin_url( 'options-general.php?page=hcctv-relay&keyok=1' ) );
		exit;
	}
	register_setting( 'hcctv_relay', 'hcctv_relay_bots', array(
		'type'              => 'string',
		'sanitize_callback' => function ( $v ) {
			return preg_replace( '/[^0-9,\s]/', '', (string) $v );
		},
		'default'           => '',
	) );
} );

add_filter( 'plugin_action_links_' . plugin_basename( __FILE__ ), function ( $links ) {
	array_unshift( $links, '<a href="' . esc_url( admin_url( 'options-general.php?page=hcctv-relay' ) ) . '">Settings</a>' );
	return $links;
} );

function hcctv_relay_page() {
	if ( ! current_user_can( 'manage_options' ) ) {
		return;
	}
	$address = rest_url( HCCTV_RELAY_NS . '/tg' );
	$check   = isset( $_GET['hcctv_check'] ) ? hcctv_relay_reach_telegram() : null; // phpcs:ignore WordPress.Security.NonceVerification
	$plain   = '' === get_option( 'permalink_structure' );
	?>
	<div class="wrap">
		<h1>Home CCTV Telegram Relay</h1>
		<p>This website passes the Home CCTV TV app's Telegram messages to Telegram, for networks where Telegram is blocked.</p>

		<h2>1. Relay address for the app</h2>
		<p>In the TV app, open <strong>Settings › Telegram alerts › Telegram relay address</strong> and enter:</p>
		<p><input type="text" readonly value="<?php echo esc_attr( $address ); ?>" style="width:100%;max-width:640px;font-size:15px;padding:6px" onclick="this.select()"></p>
		<?php if ( $plain ) : ?>
			<p style="color:#b32d2e"><strong>Permalinks are set to "Plain".</strong> Change them under Settings › Permalinks (e.g. "Post name") so this address works.</p>
		<?php endif; ?>

		<h2>2. Check that this server can reach Telegram</h2>
		<p><a class="button" href="<?php echo esc_url( admin_url( 'options-general.php?page=hcctv-relay&hcctv_check=1' ) ); ?>">Check now</a></p>
		<?php if ( null !== $check ) : ?>
			<?php if ( true === $check ) : ?>
				<p style="color:#008a20"><strong>✓ This server can reach Telegram. The relay will work.</strong></p>
			<?php else : ?>
				<p style="color:#b32d2e"><strong>✗ This server cannot reach Telegram:</strong> <?php echo esc_html( $check ); ?><br>Install the plugin on a website hosted outside Pakistan.</p>
			<?php endif; ?>
		<?php endif; ?>

		<h2>3. Security (recommended)</h2>
		<form method="post" action="options.php">
			<?php settings_fields( 'hcctv_relay' ); ?>
			<p>Only relay these bots (the number before the colon in the bot token, comma separated). Leave empty to allow any bot.</p>
			<p><input type="text" name="hcctv_relay_bots" value="<?php echo esc_attr( get_option( 'hcctv_relay_bots', '' ) ); ?>" placeholder="e.g. 9287169633" style="width:320px"></p>
			<?php submit_button( 'Save' ); ?>
		</form>

		<hr>
		<h2>Online camera view</h2>
		<p>Watch all cameras from anywhere at <a href="<?php echo esc_url( home_url( '/cctv/' ) ); ?>" target="_blank"><?php echo esc_html( home_url( '/cctv/' ) ); ?></a>. While the page is open, the TV app sends fresh pictures about every second.</p>
		<h3>A. Viewing password</h3>
		<form method="post" action="options.php">
			<?php settings_fields( 'hcctv_view' ); ?>
			<p><input type="password" name="hcctv_view_pass" value="" placeholder="<?php echo get_option( 'hcctv_view_pass' ) ? 'Password is set – type a new one to change it' : 'Choose a password'; ?>" style="width:320px" autocomplete="new-password"></p>
			<?php submit_button( 'Save password' ); ?>
		</form>
		<h3>B. In the TV app: Settings › Online view</h3>
		<p>Website:</p>
		<p><input type="text" readonly value="<?php echo esc_attr( home_url() ); ?>" style="width:100%;max-width:640px;font-size:15px;padding:6px" onclick="this.select()"></p>
		<p>Upload key:</p>
		<p><input type="text" readonly value="<?php echo esc_attr( hcctv_upload_key() ); ?>" style="width:100%;max-width:640px;font-size:15px;padding:6px;font-family:monospace" onclick="this.select()"></p>
		<p><a class="button" href="<?php echo esc_url( wp_nonce_url( admin_url( 'options-general.php?page=hcctv-relay&hcctv_newkey=1' ), 'hcctv_newkey' ) ); ?>" onclick="return confirm('Make a new key? The TV app will need the new one.')">Make a new upload key</a></p>
	</div>
	<?php
}
