import * as path from "node:path";
import { ensureWolfDir, getWolfDir, readJSON, readStdin, writeJSON } from "./shared.js";
async function main() {
    ensureWolfDir();
    const wolfDir = getWolfDir();
    const sessionFile = path.join(wolfDir, "hooks", "_session.json");
    const raw = await readStdin();
    let input;
    try {
        input = JSON.parse(raw);
    }
    catch {
        process.exit(0);
        return;
    }
    const session = readJSON(sessionFile, { context_events: [] });
    const contextEvents = Array.isArray(session.context_events) ? session.context_events : [];
    contextEvents.push({
        at: new Date().toISOString(),
        trigger: input.trigger || "unknown",
        context_tokens: safeNumber(input.context_tokens),
        context_window_size: safeNumber(input.context_window_size),
        context_usage_percent: safeNumber(input.context_usage_percent),
        message_count: safeNumber(input.message_count),
        messages_to_compact: safeNumber(input.messages_to_compact),
        is_first_compaction: Boolean(input.is_first_compaction),
    });
    session.context_events = contextEvents;
    writeJSON(sessionFile, session);
    process.exit(0);
}
function safeNumber(value) {
    return typeof value === "number" && Number.isFinite(value) ? value : 0;
}
main().catch(() => process.exit(0));
//# sourceMappingURL=pre-compact.js.map