// Sending email through Cloudflare Email Service's `send_email` binding. It is off until you configure
// it: with no EMAIL binding or MAIL_FROM var, `mailConfigured` is false and `sendMail` throws
// MailNotConfigured, so nothing else in the app changes. Setup is in CLAUDE.md, "Email".
//
// Send plain text with every HTML message, from a sending subdomain, and put identifiers and links in
// the body, never untrusted text. Rate-limit the callers: this does not.

/** The smallest part of the binding the helper uses, so tests need no Cloudflare types. */
export interface MailBinding {
  send(message: {
    from: string;
    to: string | string[];
    subject: string;
    text: string;
    html?: string;
    replyTo?: string;
  }): Promise<{ messageId: string }>;
}

export interface MailEnv {
  /** Binding (`send_email` in wrangler.jsonc). Absent until you add it. */
  EMAIL?: MailBinding;
  /** Var in wrangler.jsonc: the From address, on a domain onboarded for Email Sending. */
  MAIL_FROM?: string;
}

export interface Mail {
  to: string | string[];
  subject: string;
  /** Required, even with `html`: it is what a client that shows no HTML reads. */
  text: string;
  html?: string;
  replyTo?: string;
}

export class MailNotConfigured extends Error {
  constructor() {
    super("email is not configured: add the send_email binding and MAIL_FROM to wrangler.jsonc");
  }
}

export function mailConfigured(env: MailEnv): env is Required<MailEnv> {
  return Boolean(env.EMAIL) && typeof env.MAIL_FROM === "string" && env.MAIL_FROM !== "";
}

/** Sends one message and returns its id. Errors from the binding carry a `code` (E_RECIPIENT_SUPPRESSED, E_RATE_LIMIT_EXCEEDED, ...). */
export async function sendMail(env: MailEnv, mail: Mail): Promise<{ messageId: string }> {
  if (!mailConfigured(env)) throw new MailNotConfigured();
  if (!mail.text) throw new TypeError("a message needs a text body, even when it has html");
  return env.EMAIL.send({ from: env.MAIL_FROM, ...mail });
}
