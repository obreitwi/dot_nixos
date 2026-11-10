// `--auto-exit`: run pi in the full TUI, but exit when the prompt is done.
// For non-interactive steps, e.g. of an orchestrator (`pi --auto-exit -- "prompt"`).
// `--` before the prompt: pi parses unknown (extension) flags before the extensions load, so
// `--auto-exit PROMPT` would take the prompt as the flag's value and pi would start idle.
// On success it exits after a grace period, with code 0. Typing a letter or digit cancels the exit.
// After an error or a length stop it exits at once, with code 1.
// If the user types a letter/digit or aborts (Esc), auto-exit is off. The session stays interactive.
// Pi's TUI shutdown always ends in `process.exit(0)`.
// An `exit` listener that sets `process.exitCode` overrides this. A failed last run then exits with 1.
// The trigger is `agent_settled`, not `agent_end`.
// Retries, compaction and the ai-usage continuation start further runs after `agent_end`.
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { decide, failed, isUserKey } from "./lib.mjs";

const GRACE_SECONDS = 3;
const STATUS = "auto-exit";

export default function (pi: ExtensionAPI) {
  pi.registerFlag("auto-exit", {
    type: "boolean",
    description: "Exit automatically when the prompt is done (stays open if you type or abort)",
  });

  let armed = false;
  let lastFailed = false;
  let outcome = "completed";
  let stopReason: string | undefined;
  let timer: ReturnType<typeof setInterval> | undefined;
  let unsubscribeInput: (() => void) | undefined;

  const release = () => {
    if (timer) clearInterval(timer);
    timer = undefined;
    unsubscribeInput?.();
    unsubscribeInput = undefined;
  };

  const disarm = (ctx: ExtensionContext) => {
    if (!armed) return;
    armed = false;
    release();
    ctx.ui.setStatus(STATUS, undefined);
    ctx.ui.notify("auto-exit off: interactive session", "info");
  };

  // Only the startup arms: /new, /reload, resume and fork must not re-arm after the user took over.
  pi.on("session_start", (event, ctx) => {
    if (event.reason !== "startup" || !pi.getFlag("auto-exit") || ctx.mode !== "tui") return;
    armed = true;
    ctx.ui.setStatus(STATUS, STATUS);
    unsubscribeInput = ctx.ui.onTerminalInput((data) => {
      if (isUserKey(data)) disarm(ctx);
      return undefined; // the editor still gets the key
    });
    process.once("exit", () => {
      if (lastFailed && !process.exitCode) process.exitCode = 1;
    });
  });

  pi.on("before_agent_start", () => {
    outcome = "completed";
    stopReason = undefined;
  });

  pi.on("message_end", (event) => {
    const message = event.message as { role?: string; stopReason?: string };
    if (message.role === "assistant") stopReason = message.stopReason;
  });

  pi.on("agent_before_settle", (event) => {
    outcome = event.outcome;
  });

  pi.on("agent_settled", (event, ctx) => {
    const fail = failed({ outcome, stopReason });
    lastFailed = fail || event.aborted;
    if (event.aborted) disarm(ctx);
    const action = decide({ armed, failure: fail });
    if (action === "exit-now") ctx.shutdown();
    if (action !== "countdown") return;
    let left = GRACE_SECONDS;
    const show = () => ctx.ui.setStatus(STATUS, `auto-exit in ${left}s (type to cancel)`);
    show();
    timer = setInterval(() => {
      left -= 1;
      if (left <= 0) {
        release();
        ctx.shutdown();
      } else show();
    }, 1000);
  });

  pi.on("session_shutdown", release);
}
