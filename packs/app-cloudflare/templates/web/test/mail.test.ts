import { describe, expect, it } from "vitest";
import { MailNotConfigured, mailConfigured, sendMail } from "../src/worker/mail";

const fake = () => {
  const sent: unknown[] = [];
  return {
    sent,
    binding: {
      send: async (message: unknown) => {
        sent.push(message);
        return { messageId: "id-1" };
      },
    },
  };
};

describe("mail", () => {
  it("is off until the binding and the From address are both set", () => {
    const { binding } = fake();
    expect(mailConfigured({})).toBe(false);
    expect(mailConfigured({ EMAIL: binding })).toBe(false);
    expect(mailConfigured({ MAIL_FROM: "no-reply@send.example.com" })).toBe(false);
    expect(mailConfigured({ EMAIL: binding, MAIL_FROM: "" })).toBe(false);
    expect(mailConfigured({ EMAIL: binding, MAIL_FROM: "no-reply@send.example.com" })).toBe(true);
  });

  it("throws MailNotConfigured, and sends nothing, when it is off", async () => {
    await expect(
      sendMail({}, { to: "a@example.com", subject: "Hi", text: "Hello" }),
    ).rejects.toBeInstanceOf(MailNotConfigured);
  });

  it("sends text and html from the configured address", async () => {
    const { binding, sent } = fake();
    const env = { EMAIL: binding, MAIL_FROM: "no-reply@send.example.com" };
    const result = await sendMail(env, {
      to: "a@example.com",
      subject: "Your link",
      text: "Open https://app.example.com/x",
      html: '<p><a href="https://app.example.com/x">Open</a></p>',
    });
    expect(result).toEqual({ messageId: "id-1" });
    expect(sent).toEqual([
      {
        from: "no-reply@send.example.com",
        to: "a@example.com",
        subject: "Your link",
        text: "Open https://app.example.com/x",
        html: '<p><a href="https://app.example.com/x">Open</a></p>',
      },
    ]);
  });

  it("refuses an HTML message with no plain text", async () => {
    const { binding, sent } = fake();
    const env = { EMAIL: binding, MAIL_FROM: "no-reply@send.example.com" };
    await expect(
      sendMail(env, { to: "a@example.com", subject: "Hi", text: "", html: "<p>Hi</p>" }),
    ).rejects.toBeInstanceOf(TypeError);
    expect(sent).toEqual([]);
  });

  it("lets the binding's errors through", async () => {
    const env = {
      EMAIL: {
        send: async () => {
          throw Object.assign(new Error("suppressed"), { code: "E_RECIPIENT_SUPPRESSED" });
        },
      },
      MAIL_FROM: "no-reply@send.example.com",
    };
    await expect(
      sendMail(env, { to: "a@example.com", subject: "Hi", text: "Hello" }),
    ).rejects.toMatchObject({
      code: "E_RECIPIENT_SUPPRESSED",
    });
  });
});
