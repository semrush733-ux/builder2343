import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Royal Net icon names: Lucide SVG icons (ISC licence) in assets/icons.
class RI {
  RI._();

  static const accountBalance = 'landmark';
  static const accountBalanceWallet = 'wallet';
  static const add = 'plus';
  static const addCard = 'credit-card';
  static const adminPanelSettings = 'shield-user';
  static const alarm = 'alarm-clock';
  static const alternateEmail = 'at-sign';
  static const arrowBackIosNew = 'chevron-left';
  static const arrowForward = 'arrow-right';
  static const arrowLeft = 'arrow-left';
  static const assignment = 'clipboard-list';
  static const autoAwesome = 'sparkles';
  static const badge = 'id-card';
  static const barChart = 'chart-column';
  static const bell = 'bell';
  static const bellRing = 'bell-ring';
  static const block = 'ban';
  static const bolt = 'zap';
  static const build = 'wrench';
  static const calendarCheck = 'calendar-check';
  static const call = 'phone';
  static const campaign = 'megaphone';
  static const cancel = 'circle-x';
  static const category = 'shapes';
  static const chat = 'message-circle';
  static const check = 'check';
  static const checkCircle = 'circle-check';
  static const chevronDown = 'chevron-down';
  static const chevronLeft = 'chevron-left';
  static const chevronRight = 'chevron-right';
  static const circle = 'circle';
  static const clock = 'clock';
  static const close = 'x';
  static const copy = 'copy';
  static const creditCard = 'credit-card';
  static const currencyExchange = 'coins';
  static const delete = 'trash-2';
  static const description = 'file-text';
  static const donutLarge = 'chart-pie';
  static const edit = 'pencil';
  static const editLocationAlt = 'map-pin-pen';
  static const editNote = 'notebook-pen';
  static const error = 'circle-alert';
  static const errorOutline = 'circle-alert';
  static const event = 'calendar';
  static const eventRepeat = 'calendar-sync';
  static const expandMore = 'chevron-down';
  static const factCheck = 'clipboard-check';
  static const forwardToInbox = 'mail-plus';
  static const gridView = 'layout-grid';
  static const handshake = 'handshake';
  static const history = 'history';
  static const home = 'house';
  static const hourglassTop = 'hourglass';
  static const image = 'image';
  static const info = 'info';
  static const insights = 'chart-line';
  static const key = 'key-round';
  static const label = 'tag';
  static const list = 'list';
  static const listAlt = 'list-checks';
  static const locationCity = 'building-2';
  static const locationOn = 'map-pin';
  static const lock = 'lock';
  static const lockOpen = 'lock-open';
  static const lockReset = 'rotate-ccw-key';
  static const login = 'log-in';
  static const logout = 'log-out';
  static const mail = 'mail';
  static const map = 'map';
  static const markEmailUnread = 'mail-warning';
  static const message = 'message-square';
  static const networkCheck = 'activity';
  static const notes = 'notebook-pen';
  static const numbers = 'hash';
  static const password = 'rectangle-ellipsis';
  static const pauseCircle = 'circle-pause';
  static const payments = 'banknote';
  static const pendingActions = 'clipboard-clock';
  static const person = 'user';
  static const personAdd = 'user-plus';
  static const personAddAlt1 = 'user-plus';
  static const phoneCall = 'phone-call';
  static const phoneIphone = 'smartphone';
  static const phoneMissed = 'phone-missed';
  static const photoCamera = 'camera';
  static const photoLibrary = 'images';
  static const place = 'map-pin';
  static const playCircle = 'circle-play';
  static const radioButtonUnchecked = 'circle';
  static const receipt = 'receipt';
  static const receiptLong = 'receipt-text';
  static const refresh = 'refresh-cw';
  static const router = 'router';
  static const savings = 'piggy-bank';
  static const search = 'search';
  static const send = 'send';
  static const settings = 'settings';
  static const shieldCheck = 'shield-check';
  static const shortText = 'text';
  static const smartphone = 'smartphone';
  static const sort = 'arrow-down-up';
  static const spaceDashboard = 'layout-dashboard';
  static const speed = 'gauge';
  static const star = 'star';
  static const stickyNote2 = 'sticky-note';
  static const storefront = 'store';
  static const supportAgent = 'headset';
  static const swapVert = 'arrow-up-down';
  static const tag = 'hash';
  static const timeline = 'git-commit-vertical';
  static const timer = 'timer';
  static const toggleOn = 'toggle-right';
  static const trendingDown = 'trending-down';
  static const trendingUp = 'trending-up';
  static const undo = 'undo-2';
  static const upload = 'upload';
  static const users = 'users';
  static const verified = 'badge-check';
  static const visibility = 'eye';
  static const visibilityOff = 'eye-off';
  static const warning = 'triangle-alert';
  static const wifi = 'wifi';
  static const wifiOff = 'wifi-off';
  static const workspacePremium = 'crown';
}

/// Draws a Lucide SVG icon in one colour.
class RIcon extends StatelessWidget {
  const RIcon(this.name, {super.key, this.size = 24, this.color, this.strokeWidth});

  /// Icon name, e.g. [RI.wallet].
  final String name;
  final double size;
  final Color? color;

  /// Not used by the SVG files; kept so callers can match Material's API.
  final double? strokeWidth;

  @override
  Widget build(BuildContext context) {
    final c = color ?? IconTheme.of(context).color ?? const Color(0xFFFFFFFF);
    return SizedBox(
      width: size,
      height: size,
      child: SvgPicture.asset(
        'assets/icons/$name.svg',
        package: 'royal_core',
        width: size,
        height: size,
        colorFilter: ColorFilter.mode(c, BlendMode.srcIn),
      ),
    );
  }
}
