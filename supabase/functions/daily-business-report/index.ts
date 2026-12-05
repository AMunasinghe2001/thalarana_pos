import { createClient } from "npm:@supabase/supabase-js@2";

const COLOMBO_TIME_ZONE = "Asia/Colombo";

type JsonRecord = Record<string, unknown>;
type RuntimeConfig = {
  supabaseUrl: string;
  supabaseKey: string;
  cronSecret: string;
  resendApiKey: string;
  reportFromEmail: string;
};

function env(name: string): string {
  const value = Deno.env.get(name)?.trim();
  if (!value) throw new Error(`Missing Edge Function secret: ${name}`);
  return value;
}

function supabaseSecretKey(): string {
  const keys = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (keys) {
    const parsed = JSON.parse(keys) as Record<string, string>;
    if (parsed.default) return parsed.default;
  }
  return env("SUPABASE_SERVICE_ROLE_KEY");
}

function readConfig(cronSecret: string): RuntimeConfig {
  return {
    supabaseUrl: env("SUPABASE_URL"),
    supabaseKey: supabaseSecretKey(),
    cronSecret,
    resendApiKey: env("RESEND_API_KEY"),
    reportFromEmail: env("REPORT_FROM_EMAIL"),
  };
}

function requestSecrets(request: Request): string[] {
  const values: string[] = [];
  const sharedSecret = request.headers.get("x-cron-secret")?.trim();
  if (sharedSecret) values.push(sharedSecret);

  const authorization = request.headers.get("authorization")?.trim() ?? "";
  const bearerMatch = /^Bearer\s+(.+)$/i.exec(authorization);
  if (bearerMatch?.[1]?.trim()) values.push(bearerMatch[1].trim());
  return values;
}

// Compare digests so the comparison does not stop at the first mismatched
// character. The scheduler secret itself is never logged or returned.
async function secureEquals(left: string, right: string): Promise<boolean> {
  const encoder = new TextEncoder();
  const [leftDigest, rightDigest] = await Promise.all([
    crypto.subtle.digest("SHA-256", encoder.encode(left)),
    crypto.subtle.digest("SHA-256", encoder.encode(right)),
  ]);
  const leftBytes = new Uint8Array(leftDigest);
  const rightBytes = new Uint8Array(rightDigest);
  let difference = leftBytes.length ^ rightBytes.length;
  for (let index = 0; index < leftBytes.length; index++) {
    difference |= leftBytes[index] ^ (rightBytes[index] ?? 0);
  }
  return difference === 0;
}

async function isAuthorized(
  request: Request,
  expectedSecret: string,
): Promise<boolean> {
  const suppliedSecrets = requestSecrets(request);
  if (suppliedSecrets.length === 0) return false;
  const results = await Promise.all(
    suppliedSecrets.map((secret) => secureEquals(secret, expectedSecret)),
  );
  return results.some(Boolean);
}

function jsonResponse(body: JsonRecord, status = 200): Response {
  return Response.json(body, {
    status,
    headers: { "Cache-Control": "no-store" },
  });
}

function colomboDate(now = new Date()): string {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: COLOMBO_TIME_ZONE,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).formatToParts(now);
  const value = (type: string) => parts.find((part) => part.type === type)?.value;
  return `${value("year")}-${value("month")}-${value("day")}`;
}

function escapeHtml(value: unknown): string {
  return String(value ?? "")
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#039;");
}

function displayRestaurantName(value: unknown): string {
  return String(value || "Thal Arana Restaurant")
    .replace(/Thal Arana Rice\s*&\s*Koththu/gi, "Thal Arana Restaurant")
    .replace(/Thalarana/gi, "Thal Arana");
}

function cents(value: unknown): number {
  const number = Number(value ?? 0);
  return Number.isFinite(number) ? Math.round(number) : 0;
}

function money(value: unknown): string {
  const amount = cents(value) / 100;
  return new Intl.NumberFormat("en-LK", {
    style: "currency",
    currency: "LKR",
    minimumFractionDigits: 2,
  }).format(amount);
}

function rows(
  values: unknown,
  emptyText: string,
  valueKey = "amount_cents",
): string {
  if (!Array.isArray(values) || values.length === 0) {
    return `<tr><td colspan="3" class="empty">${escapeHtml(emptyText)}</td></tr>`;
  }
  return values.map((raw) => {
    const row = raw as JsonRecord;
    return `<tr><td>${escapeHtml(row.label ?? row.item_name)}</td><td class="center">${escapeHtml(row.count ?? row.quantity_sold ?? 0)}</td><td class="amount">${money(row[valueKey])}</td></tr>`;
  }).join("");
}

function buildHtml(
  profile: JsonRecord,
  report: JsonRecord,
  products: unknown[],
  lowStock: unknown[],
  date: string,
): string {
  const restaurant = escapeHtml(displayRestaurantName(profile.restaurant_name));
  const sales = cents(report.sales_cents);
  const income = cents(report.income_cents);
  const expenses = cents(report.expense_cents);
  const net = sales + income - expenses;
  const showSales = profile.send_sales !== false;
  const showExpenses = profile.send_expenses !== false;
  const showInventory = profile.send_inventory !== false;
  const stockRows = lowStock.length === 0
    ? '<tr><td colspan="3" class="empty">No low-stock items.</td></tr>'
    : lowStock.map((raw) => {
      const item = raw as JsonRecord;
      const quantity = Number(item.stock_quantity ?? 0);
      const status = quantity <= 0 ? "Sold out" : "Low stock";
      return `<tr><td>${escapeHtml(item.name)}</td><td class="center">${quantity}</td><td class="amount">${status}</td></tr>`;
    }).join("");

  return `<!doctype html>
<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Daily report ${date}</title>
<style>
body{margin:0;padding:20px;background:#f3f5f4;color:#202722;font-family:Arial,sans-serif}.wrap{max-width:680px;margin:auto;background:#fff;border:1px solid #dfe5e1;border-radius:14px;overflow:hidden}.head{padding:24px 28px;background:#17201a;color:#fff;border-bottom:3px solid #26c778}.head h1{margin:0;color:#26c778;font-size:22px}.head p{margin:7px 0 0;color:#b6c3ba}.body{padding:24px 28px}.cards{display:flex;flex-wrap:wrap;gap:10px}.card{flex:1;min-width:130px;padding:13px;border-radius:9px;background:#f4f8f5;border:1px solid #dce8df}.label{font-size:11px;text-transform:uppercase;color:#607066}.value{margin-top:5px;font-size:19px;font-weight:800}.green{color:#15803d}.orange{color:#c65f18}.blue{color:#087aa5}.red{color:#c53030}h2{font-size:15px;margin:25px 0 9px}table{width:100%;border-collapse:collapse;font-size:13px}th,td{padding:9px 10px;border-bottom:1px solid #edf0ee;text-align:left}th{background:#f6f8f7;color:#667169}.center{text-align:center}.amount{text-align:right;font-weight:700}.empty{text-align:center;color:#8a948d}.foot{margin-top:26px;padding-top:14px;border-top:1px solid #e8ece9;text-align:center;color:#89928c;font-size:11px}
</style></head><body><div class="wrap"><div class="head"><h1>${restaurant}</h1><p>Daily business report · ${date} · Asia/Colombo</p></div><div class="body">
<div class="cards">
${showSales ? `<div class="card"><div class="label">Net sales</div><div class="value green">${money(sales)}</div><div>${escapeHtml(report.order_count ?? 0)} completed orders</div></div>` : ""}
<div class="card"><div class="label">Other income</div><div class="value blue">${money(income)}</div></div>
${showExpenses ? `<div class="card"><div class="label">Expenses</div><div class="value orange">${money(expenses)}</div></div>` : ""}
<div class="card"><div class="label">Net balance</div><div class="value ${net >= 0 ? "green" : "red"}">${money(net)}</div></div>
</div>
${showSales ? `<h2>Payment breakdown</h2><table><thead><tr><th>Method</th><th class="center">Orders</th><th class="amount">Amount</th></tr></thead><tbody>${rows(report.payments,"No completed payments.")}</tbody></table><h2>Top-selling items</h2><table><thead><tr><th>Item</th><th class="center">Qty</th><th class="amount">Sales</th></tr></thead><tbody>${rows(products,"No items sold.")}</tbody></table>` : ""}
${showExpenses ? `<h2>Expenses by category</h2><table><thead><tr><th>Category</th><th class="center">Entries</th><th class="amount">Amount</th></tr></thead><tbody>${rows(report.expenses,"No expenses recorded.")}</tbody></table>` : ""}
${showInventory ? `<h2>Inventory attention</h2><table><thead><tr><th>Item</th><th class="center">Stock</th><th class="amount">Status</th></tr></thead><tbody>${stockRows}</tbody></table>` : ""}
<div class="foot">Automatically generated by ${restaurant} POS. This date follows Sri Lanka business time.</div>
</div></div></body></html>`;
}

Deno.serve(async (request) => {
  if (request.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  let cronSecret: string;
  try {
    cronSecret = env("REPORT_CRON_SECRET");
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    console.error("Daily report configuration error", { message });
    return jsonResponse({ error: "Edge Function is not configured" }, 500);
  }

  if (!(await isAuthorized(request, cronSecret))) {
    return jsonResponse({ error: "Unauthorized" }, 401);
  }

  let config: RuntimeConfig;
  try {
    config = readConfig(cronSecret);
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    console.error("Daily report configuration error", { message });
    return jsonResponse({ error: "Edge Function is not configured" }, 500);
  }

  let businessDate = colomboDate();
  try {
    const body = await request.json() as { business_date?: string };
    if (body.business_date && /^\d{4}-\d{2}-\d{2}$/.test(body.business_date)) {
      businessDate = body.business_date;
    }
  } catch {
    // The scheduled request may intentionally have no JSON body.
  }

  const supabase = createClient(config.supabaseUrl, config.supabaseKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  let claimed = false;
  let recipient = "";

  try {
    const { data: profile, error: profileError } = await supabase
      .from("admin_profile")
      .select(
        "restaurant_name,owner_email,report_recipient_email,daily_report_enabled,send_sales,send_expenses,send_inventory",
      )
      .limit(1)
      .maybeSingle();
    if (profileError) throw profileError;
    if (!profile) throw new Error("Admin profile is not configured");
    if (profile.daily_report_enabled !== true) {
      return jsonResponse({ ok: true, skipped: "daily_report_disabled" });
    }

    recipient = String(
      profile.report_recipient_email || profile.owner_email || "",
    ).trim();
    if (!recipient) throw new Error("Report recipient email is not configured");

    const { data: claim, error: claimError } = await supabase.rpc(
      "claim_daily_report_delivery",
      { p_business_date: businessDate, p_recipient_email: recipient },
    );
    if (claimError) throw claimError;
    claimed = claim === true;
    if (!claimed) {
      return jsonResponse({
        ok: true,
        skipped: "already_sent_or_in_progress",
        businessDate,
      });
    }

    const [reportResult, productResult, stockResult] = await Promise.all([
      supabase.rpc("get_business_report", {
        p_start: businessDate, p_end: businessDate, p_bucket: "hour",
      }),
      supabase.rpc("get_top_selling_products", {
        p_start: businessDate, p_end: businessDate, p_limit: 8,
      }),
      supabase.from("items").select("name,stock_quantity")
        .not("stock_quantity", "is", null).lte("stock_quantity", 5)
        .order("stock_quantity").order("name").limit(20),
    ]);
    if (reportResult.error) throw reportResult.error;
    if (productResult.error) throw productResult.error;
    if (stockResult.error) throw stockResult.error;

    const html = buildHtml(
      profile as JsonRecord,
      (reportResult.data ?? {}) as JsonRecord,
      (productResult.data ?? []) as unknown[],
      (stockResult.data ?? []) as unknown[],
      businessDate,
    );
    const resendResponse = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${config.resendApiKey}`,
        "Content-Type": "application/json",
        "Idempotency-Key": `daily-business-report/${businessDate}`,
      },
      body: JSON.stringify({
        from: config.reportFromEmail,
        to: [recipient],
        subject: `Daily Business Report (${businessDate}) - ${displayRestaurantName(profile.restaurant_name)}`,
        html,
      }),
    });
    const resendBody = await resendResponse.json().catch(() => ({})) as JsonRecord;
    if (!resendResponse.ok) {
      throw new Error(`Resend ${resendResponse.status}: ${JSON.stringify(resendBody)}`);
    }

    const { error: finishError } = await supabase.rpc(
      "finish_daily_report_delivery",
      {
        p_business_date: businessDate,
        p_success: true,
        p_provider_message_id: String(resendBody.id ?? ""),
        p_error_message: null,
      },
    );
    if (finishError) throw finishError;
    return jsonResponse({
      ok: true,
      businessDate,
      recipient,
      messageId: resendBody.id,
    });
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    if (claimed) {
      await supabase.rpc("finish_daily_report_delivery", {
        p_business_date: businessDate,
        p_success: false,
        p_provider_message_id: null,
        p_error_message: message,
      });
    }
    console.error("Daily report delivery failed", { businessDate, recipient, message });
    return jsonResponse({ ok: false, businessDate, error: message }, 500);
  }
});
