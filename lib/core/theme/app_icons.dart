import 'package:flutter/widgets.dart' show IconData;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:lucide_icons_flutter/lucide_icons_600.dart';

/// Íconos de Inti: Lucide, de trazo, igual en iOS y Android.
///
/// Cada concepto tiene un solo ícono en toda la app. Las pantallas usan estos
/// nombres, nunca la biblioteca directamente.
abstract final class AppIcons {
  // Pestañas. La activa usa el mismo dibujo con trazo más grueso.
  static const IconData home = LucideIcons.house;
  static const IconData homeActive = LucideIcons600.house;
  static const IconData transactions = LucideIcons.receiptText;
  static const IconData transactionsActive = LucideIcons600.receiptText;
  static const IconData planning = LucideIcons.target;
  static const IconData planningActive = LucideIcons600.target;
  static const IconData accounts = LucideIcons.walletMinimal;
  static const IconData accountsActive = LucideIcons600.walletMinimal;

  // Navegación.
  static const IconData backApple = LucideIcons.chevronLeft;
  static const IconData backAndroid = LucideIcons.arrowLeft;
  static const IconData close = LucideIcons.x;
  static const IconData previous = LucideIcons.chevronLeft;
  static const IconData next = LucideIcons.chevronRight;
  static const IconData expand = LucideIcons.chevronDown;
  static const IconData pick = LucideIcons.chevronsUpDown;
  static const IconData search = LucideIcons.search;
  static const IconData filter = LucideIcons.slidersHorizontal;
  static const IconData more = LucideIcons.ellipsis;
  static const IconData settings = LucideIcons.settings;
  static const IconData bell = LucideIcons.bell;

  // Acciones.
  static const IconData add = LucideIcons.plus;
  static const IconData remove = LucideIcons.minus;
  static const IconData edit = LucideIcons.pencil;
  static const IconData delete = LucideIcons.trash2;
  static const IconData copy = LucideIcons.copy;
  static const IconData share = LucideIcons.share2;
  static const IconData send = LucideIcons.send;
  static const IconData undo = LucideIcons.undo2;
  static const IconData backspace = LucideIcons.delete;
  static const IconData camera = LucideIcons.camera;
  static const IconData signOut = LucideIcons.logOut;
  static const IconData pause = LucideIcons.pause;
  static const IconData play = LucideIcons.play;
  static const IconData note = LucideIcons.notebookPen;

  // Mover y registrar plata.
  static const IconData expense = LucideIcons.arrowUpRight;
  static const IconData income = LucideIcons.arrowDownLeft;
  static const IconData transfer = LucideIcons.arrowLeftRight;
  static const IconData scan = LucideIcons.scanText;
  static const IconData import = LucideIcons.fileUp;
  static const IconData export = LucideIcons.fileDown;

  // Estados.
  static const IconData check = LucideIcons.check;
  static const IconData success = LucideIcons.circleCheck;
  static const IconData info = LucideIcons.info;
  static const IconData warning = LucideIcons.triangleAlert;
  static const IconData error = LucideIcons.circleAlert;
  static const IconData offline = LucideIcons.cloudOff;
  static const IconData syncing = LucideIcons.refreshCw;
  static const IconData blocked = LucideIcons.ban;
  static const IconData pending = LucideIcons.hourglass;
  static const IconData celebrate = LucideIcons.partyPopper;

  // Cuentas y plata.
  static const IconData bank = LucideIcons.landmark;
  static const IconData wallet = LucideIcons.wallet;
  static const IconData card = LucideIcons.creditCard;
  static const IconData cash = LucideIcons.banknote;
  static const IconData connect = LucideIcons.link2;
  static const IconData disconnect = LucideIcons.link2Off;
  static const IconData netWorth = LucideIcons.chartSpline;
  static const IconData investments = LucideIcons.trendingUp;
  static const IconData debtPlan = LucideIcons.trendingDown;

  // Planes.
  static const IconData budget = LucideIcons.gauge;
  static const IconData goal = LucideIcons.flag;
  static const IconData savings = LucideIcons.piggyBank;
  static const IconData report = LucideIcons.chartNoAxesColumn;
  static const IconData recurring = LucideIcons.repeat;
  static const IconData rules = LucideIcons.wandSparkles;
  static const IconData summary = LucideIcons.fileText;
  static const IconData taxes = LucideIcons.calendarDays;
  static const IconData calendar = LucideIcons.calendarClock;
  static const IconData simulate = LucideIcons.calculator;
  static const IconData percent = LucideIcons.percent;

  // Compartir.
  static const IconData people = LucideIcons.usersRound;
  static const IconData person = LucideIcons.userRound;
  static const IconData addPerson = LucideIcons.userRoundPlus;
  static const IconData removePerson = LucideIcons.userRoundMinus;
  static const IconData split = LucideIcons.split;
  static const IconData debt = LucideIcons.handshake;
  static const IconData sharedGoal = LucideIcons.handCoins;
  static const IconData trip = LucideIcons.plane;
  static const IconData plan = LucideIcons.ticket;
  static const IconData gift = LucideIcons.gift;

  // Negocio.
  static const IconData business = LucideIcons.store;
  static const IconData invoice = LucideIcons.receipt;
  static const IconData quote = LucideIcons.fileCheck;
  static const IconData invoiceTemplate = LucideIcons.calendarSync;
  static const IconData paymentLink = LucideIcons.link;
  static const IconData reconcile = LucideIcons.banknoteCheck;
  static const IconData bill = LucideIcons.truck;
  static const IconData accountant = LucideIcons.briefcaseBusiness;
  static const IconData vat = LucideIcons.badgePercent;

  // Seguridad, perfil y datos.
  static const IconData fingerprint = LucideIcons.fingerprintPattern;
  static const IconData face = LucideIcons.scanFace;
  static const IconData pin = LucideIcons.keyRound;
  static const IconData lock = LucideIcons.lockKeyhole;
  static const IconData shield = LucideIcons.shieldCheck;
  static const IconData show = LucideIcons.eye;
  static const IconData hide = LucideIcons.eyeOff;
  static const IconData mail = LucideIcons.mail;
  static const IconData phone = LucideIcons.smartphone;
  static const IconData tablet = LucideIcons.tablet;
  static const IconData devices = LucideIcons.monitorSmartphone;
  static const IconData identity = LucideIcons.idCard;
  static const IconData data = LucideIcons.braces;
  static const IconData table = LucideIcons.table;
  static const IconData palette = LucideIcons.palette;
  static const IconData light = LucideIcons.sun;
  static const IconData dark = LucideIcons.moon;
  static const IconData vibration = LucideIcons.vibrate;

  // Categorías de gasto e ingreso.
  static const IconData groceries = LucideIcons.shoppingBasket;
  static const IconData transport = LucideIcons.bus;
  static const IconData outings = LucideIcons.coffee;
  static const IconData health = LucideIcons.heartPulse;
  static const IconData household = LucideIcons.lamp;
  static const IconData software = LucideIcons.laptop;
  static const IconData fees = LucideIcons.banknoteArrowUp;
  static const IconData betweenPeople = LucideIcons.usersRound;
  static const IconData subscriptions = LucideIcons.repeat;
  static const IconData other = LucideIcons.shapes;

  // Inversiones.
  static const IconData fund = LucideIcons.chartPie;
  static const IconData stocks = LucideIcons.chartCandlestick;
  static const IconData crypto = LucideIcons.bitcoin;
  static const IconData pension = LucideIcons.umbrella;
}
