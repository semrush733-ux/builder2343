<?php
/**
 * Plugin Name: BWP Home CCTV Telegram Relay
 * Description: Lets the Home CCTV TV app reach Telegram through this website, for networks where Telegram is blocked. Only Telegram Bot API calls are forwarded.
 * Version:     1.0.0
 * Author:      BWP Experts
 * Author URI:  https://bwpexperts.com
 * License:     GPL2
 * Requires PHP: 7.2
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

/* ------------------------------------------------------------------ settings page */

add_action( 'admin_menu', function () {
	add_options_page( 'Home CCTV Relay', 'Home CCTV Relay', 'manage_options', 'hcctv-relay', 'hcctv_relay_page' );
} );

add_action( 'admin_init', function () {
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
	</div>
	<?php
}
