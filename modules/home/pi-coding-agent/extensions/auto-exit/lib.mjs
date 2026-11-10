// Pure decision logic of the auto-exit extension (kept free of pi imports so `node --test` can run it).

/** Did the last run fail? `stopReason` is the one of the last assistant message. */
export const failed = ({ outcome, stopReason }) => outcome === "error" || stopReason === "error" || stopReason === "length";

/** What to do when the session settled: "stay" (user is in charge), "exit-now" (failure) or "countdown" (success). */
export const decide = ({ armed, failure }) => (!armed ? "stay" : failure ? "exit-now" : "countdown");

// Terminal reports are no keystrokes, and pi's TUI passes many of them on (cell size `CSI 6;h;w t`, colour scheme
// `CSI ?997;n n`, mouse `CSI <…M`, focus, kitty key releases, OSC replies, …). Rather than list them all, strip every
// escape sequence (CSI, OSC/DCS/APC/PM/SOS strings, two-byte ESC) and count only ASCII letters and digits as typing.
const ESCAPES = /\x1b(\[[\x30-\x3f]*[\x20-\x2f]*[\x40-\x7e]|[\]P_^X].*?(\x07|\x1b\\|$)|[\x20-\x7e])/gs;

/** Does this raw terminal input come from the user typing (an ASCII letter or digit, also inside a paste)? */
export const isUserKey = (data) => /[A-Za-z0-9]/.test(data.replace(ESCAPES, ""));
