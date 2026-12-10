import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

/**
 * Footer status for the provider prompt cache: minutes left while it is warm,
 * the context size it would cost to rebuild once it lapses.
 *
 * Anthropic refreshes a cache entry when a request reads it, so the clock starts
 * at the last assistant request's start. Pi's own cache warming refreshes the
 * entry while idle, which restarts the clock too.
 */

const KEY = "cache";
const SHORT_TTL_S = 300;
const LONG_TTL_S = 3600;
const TICK_MS = 15_000;
// Rebuilding a small context costs about as much as the message that triggers it.
const COLD_WARN_MIN_TOKENS = 20_000;

function compact(n: number): string {
	if (n >= 1_000_000) return `${(n / 1_000_000).toFixed(1)}M`;
	if (n >= 1_000) return `${Math.round(n / 1_000)}k`;
	return String(n);
}

function countdown(ms: number): string {
	const m = Math.floor(ms / 60_000);
	if (m < 1) return "<1m";
	if (m < 60) return `${m}m`;
	return `${Math.floor(m / 60)}h${String(m % 60).padStart(2, "0")}m`;
}

export default function (pi: ExtensionAPI) {
	let anchorMs: number | null = null;
	let ttlS = SHORT_TTL_S;
	let requestStartMs = Date.now();
	let timer: ReturnType<typeof setInterval> | undefined;
	let lastCtx: any;

	function render(ctx: any) {
		try {
			const theme = ctx.ui.theme;
			// While a run is streaming the cache is being read or rebuilt, so neither number means anything.
			if (anchorMs === null || !ctx.isIdle()) {
				ctx.ui.setStatus(KEY, undefined);
				return;
			}
			const remaining = anchorMs + ttlS * 1000 - Date.now();
			if (remaining > 0) {
				const color = remaining < 60_000 ? "warning" : "dim";
				ctx.ui.setStatus(KEY, theme.fg(color, `⧗ ${countdown(remaining)}`));
				return;
			}
			const tokens = ctx.getContextUsage?.()?.tokens;
			if (tokens && tokens >= COLD_WARN_MIN_TOKENS) {
				ctx.ui.setStatus(KEY, theme.fg("error", `❄ cold ${compact(tokens)}`));
			} else {
				ctx.ui.setStatus(KEY, undefined);
			}
		} catch {
			// A stale ctx after a session switch must not break the footer.
		}
	}

	function restore(ctx: any) {
		anchorMs = null;
		ttlS = SHORT_TTL_S;
		let compacted = false;
		try {
			for (const entry of ctx.sessionManager.getBranch()) {
				if (entry.type === "compaction" || entry.type === "branch_summary") {
					compacted = true;
					continue;
				}
				if (entry.type !== "message") continue;
				const m = entry.message;
				if (m?.role !== "assistant" || m.stopReason === "aborted" || m.stopReason === "error") continue;
				const u = m.usage;
				if (!u || !(u.cacheRead || u.cacheWrite)) continue;
				ttlS = u.cacheWrite1h ? LONG_TTL_S : u.cacheWrite ? SHORT_TTL_S : ttlS;
				anchorMs = typeof m.timestamp === "number" ? m.timestamp : Date.parse(entry.timestamp);
				compacted = false;
			}
		} catch {
			anchorMs = null;
		}
		// A compaction rewrites the prompt, so the old entry no longer applies.
		if (compacted) anchorMs = 0;
	}

	pi.on("session_start", async (_event, ctx) => {
		lastCtx = ctx;
		restore(ctx);
		render(ctx);
		clearInterval(timer);
		timer = setInterval(() => lastCtx && render(lastCtx), TICK_MS);
		timer.unref?.();
	});

	pi.on("session_shutdown", async () => {
		clearInterval(timer);
		timer = undefined;
		lastCtx = undefined;
	});

	pi.on("message_start", async (event: any, ctx) => {
		lastCtx = ctx;
		if (event.message?.role === "assistant") requestStartMs = Date.now();
		render(ctx);
	});

	pi.on("message_end", async (event: any, ctx) => {
		lastCtx = ctx;
		const m = event.message;
		if (m?.role === "assistant" && m.stopReason !== "aborted" && m.stopReason !== "error") {
			const u = m.usage;
			if (u && (u.cacheRead || u.cacheWrite)) {
				ttlS = u.cacheWrite1h ? LONG_TTL_S : u.cacheWrite ? SHORT_TTL_S : ttlS;
				anchorMs = requestStartMs;
			}
		}
		render(ctx);
	});

	pi.on("agent_settled", async (_event, ctx) => {
		lastCtx = ctx;
		render(ctx);
	});

	pi.on("cache_warming_decision", async (event: any, ctx) => {
		lastCtx = ctx;
		if (event.action === "warm") anchorMs = Date.now();
	});

	// A cache belongs to one model and one prompt, so a switch or a compaction lapses it.
	pi.on("model_select", async (_event, ctx) => {
		lastCtx = ctx;
		anchorMs = 0;
		render(ctx);
	});

	pi.on("session_compact", async (_event, ctx) => {
		lastCtx = ctx;
		anchorMs = 0;
		render(ctx);
	});
}
