class AdminProfile {
  const AdminProfile({
    this.restaurantName = 'Thalarana Restaurant',
    this.ownerName = '',
    this.ownerEmail = '',
    this.phone = '',
    this.reportRecipientEmail = '',
    this.dailyReportEnabled = true,
    this.dailyReportTime = '23:59',
    this.sendSales = true,
    this.sendExpenses = true,
    this.sendInventory = true,
    this.customerHistoryEnabled = false,
    this.resendApiKey = '',
    this.lowStockThreshold = 5,
    this.expiryWarningDays = 30,
    this.supplierCreditDays = 3,
    this.defaultOrderType = 'takeaway',
    this.defaultPaymentMethod = 'cash',
    this.askCashTender = true,
    this.autoPrintKot = true,
    this.adminPin = '',
  });

  final String restaurantName;
  final String ownerName;
  final String ownerEmail;
  final String phone;
  final String reportRecipientEmail;
  final bool dailyReportEnabled;
  final String dailyReportTime;
  final bool sendSales;
  final bool sendExpenses;
  final bool sendInventory;
  final bool customerHistoryEnabled;
  final String resendApiKey;
  final int lowStockThreshold;
  final int expiryWarningDays;
  final int supplierCreditDays;
  final String defaultOrderType;
  final String defaultPaymentMethod;
  final bool askCashTender;
  final bool autoPrintKot;
  final String adminPin;

  String get effectiveEmail => reportRecipientEmail.trim().isNotEmpty
      ? reportRecipientEmail.trim()
      : ownerEmail.trim();

  factory AdminProfile.fromJson(Map<String, dynamic> json) => AdminProfile(
    restaurantName:
        json['restaurant_name'] as String? ?? 'Thalarana Restaurant',
    ownerName: json['owner_name'] as String? ?? '',
    ownerEmail: json['owner_email'] as String? ?? '',
    phone: json['phone'] as String? ?? '',
    reportRecipientEmail: json['report_recipient_email'] as String? ?? '',
    dailyReportEnabled: json['daily_report_enabled'] as bool? ?? true,
    dailyReportTime: json['daily_report_time'] as String? ?? '23:59',
    sendSales: json['send_sales'] as bool? ?? true,
    sendExpenses: json['send_expenses'] as bool? ?? true,
    sendInventory: json['send_inventory'] as bool? ?? true,
    customerHistoryEnabled: json['customer_history_enabled'] as bool? ?? false,
    resendApiKey: json['resend_api_key'] as String? ?? '',
    lowStockThreshold: (json['low_stock_threshold'] as num?)?.toInt() ?? 5,
    expiryWarningDays: (json['expiry_warning_days'] as num?)?.toInt() ?? 30,
    supplierCreditDays: (json['supplier_credit_days'] as num?)?.toInt() ?? 3,
    defaultOrderType: json['default_order_type'] as String? ?? 'takeaway',
    defaultPaymentMethod: json['default_payment_method'] as String? ?? 'cash',
    askCashTender: json['ask_cash_tender'] as bool? ?? true,
    autoPrintKot: json['auto_print_kot'] as bool? ?? true,
    adminPin: json['admin_pin'] as String? ?? '',
  );

  Map<String, dynamic> toJson() => {
    'restaurant_name': restaurantName,
    'owner_name': ownerName,
    'owner_email': ownerEmail,
    'phone': phone,
    'report_recipient_email': reportRecipientEmail,
    'daily_report_enabled': dailyReportEnabled,
    'daily_report_time': dailyReportTime,
    'send_sales': sendSales,
    'send_expenses': sendExpenses,
    'send_inventory': sendInventory,
    'customer_history_enabled': customerHistoryEnabled,
    'resend_api_key': resendApiKey,
    'low_stock_threshold': lowStockThreshold,
    'expiry_warning_days': expiryWarningDays,
    'supplier_credit_days': supplierCreditDays,
    'default_order_type': defaultOrderType,
    'default_payment_method': defaultPaymentMethod,
    'ask_cash_tender': askCashTender,
    'auto_print_kot': autoPrintKot,
    'admin_pin': adminPin,
  };

  AdminProfile copyWith({
    String? restaurantName,
    String? ownerName,
    String? ownerEmail,
    String? phone,
    String? reportRecipientEmail,
    bool? dailyReportEnabled,
    String? dailyReportTime,
    bool? sendSales,
    bool? sendExpenses,
    bool? sendInventory,
    bool? customerHistoryEnabled,
    String? resendApiKey,
    int? lowStockThreshold,
    int? expiryWarningDays,
    int? supplierCreditDays,
    String? defaultOrderType,
    String? defaultPaymentMethod,
    bool? askCashTender,
    bool? autoPrintKot,
    String? adminPin,
  }) => AdminProfile(
    restaurantName: restaurantName ?? this.restaurantName,
    ownerName: ownerName ?? this.ownerName,
    ownerEmail: ownerEmail ?? this.ownerEmail,
    phone: phone ?? this.phone,
    reportRecipientEmail: reportRecipientEmail ?? this.reportRecipientEmail,
    dailyReportEnabled: dailyReportEnabled ?? this.dailyReportEnabled,
    dailyReportTime: dailyReportTime ?? this.dailyReportTime,
    sendSales: sendSales ?? this.sendSales,
    sendExpenses: sendExpenses ?? this.sendExpenses,
    sendInventory: sendInventory ?? this.sendInventory,
    customerHistoryEnabled:
        customerHistoryEnabled ?? this.customerHistoryEnabled,
    resendApiKey: resendApiKey ?? this.resendApiKey,
    lowStockThreshold: lowStockThreshold ?? this.lowStockThreshold,
    expiryWarningDays: expiryWarningDays ?? this.expiryWarningDays,
    supplierCreditDays: supplierCreditDays ?? this.supplierCreditDays,
    defaultOrderType: defaultOrderType ?? this.defaultOrderType,
    defaultPaymentMethod: defaultPaymentMethod ?? this.defaultPaymentMethod,
    askCashTender: askCashTender ?? this.askCashTender,
    autoPrintKot: autoPrintKot ?? this.autoPrintKot,
    adminPin: adminPin ?? this.adminPin,
  );
}
