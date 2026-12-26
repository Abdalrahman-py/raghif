// TweetSMS JSON API (https://www.tweetsms.ps/new_dashboard/docs.html).
//
// Every reply is HTTP 200; `code` 999 is the only success. Never retried here:
// a retry can text (and charge) twice, and 5 wrong-key replies lock the account.

export interface SmsConfig {
  apiKey: string;
  /** A sender name with status Active on the account. */
  sender: string;
}

/** "unknown": no reply in time, so the text may still arrive. */
export type SmsResult = "accepted" | "rejected" | "unknown";

export async function sendSms(
  cfg: SmsConfig,
  fetchFn: typeof fetch,
  phone: string,
  message: string,
): Promise<SmsResult> {
  try {
    const res = await fetchFn("https://tweetsms.ps/api.php/office/sendsms", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        api_key: cfg.apiKey,
        sender: cfg.sender,
        to: phone.replace(/^0/, "970"),
        message,
      }),
      // Auth drops the code if its hook takes over 5 seconds, so stop before.
      signal: AbortSignal.timeout(3_500),
    });
    const body = await res.json();
    if (Number(body?.code) !== 999) {
      console.error("tweetsms rejected the send, code", body?.code);
      return "rejected";
    }
    // Accepted without an id means held for review: it may arrive late.
    if (!body.message_id) console.warn("tweetsms accepted without message_id (held?)");
    return "accepted";
  } catch (err) {
    const name = (err as Error)?.name;
    console.error("tweetsms call failed:", name);
    return name === "TimeoutError" ? "unknown" : "rejected";
  }
}
