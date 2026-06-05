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
    const session = readJSON(sessionFile, {});
    session.session_end = {
        at: new Date().toISOString(),
        session_id: input.session_id,
        reason: input.reason || "unknown",
        duration_ms: safeNumber(input.duration_ms),
        is_background_agent: Boolean(input.is_background_agent),
        final_status: input.final_status || "unknown",
        error_message: input.error_message,
    };
    writeJSON(sessionFile, session);
    writeSessionToLedger(wolfDir, session);
    process.exit(0);
}
function safeNumber(value) {
    return typeof value === "number" && Number.isFinite(value) ? value : 0;
}
// Persist the in-memory hook session into the dashboard ledger when Cursor ends a session.
// Cursor can fire sessionEnd more than once during recovery, so replacement is keyed by id + start time.
function writeSessionToLedger(wolfDir, session) {
    const ledgerPath = path.join(wolfDir, "token-ledger.json");
    const ledger = readJSON(ledgerPath, createEmptyLedger());
    normalizeLedger(ledger);
    const ledgerSession = buildLedgerSession(session);
    const existingIndex = ledger.sessions.findIndex((entry) => entry.id === ledgerSession.id && entry.started === ledgerSession.started);
    if (existingIndex >= 0) {
        ledger.sessions[existingIndex] = ledgerSession;
    }
    else {
        ledger.sessions.push(ledgerSession);
    }
    recalculateLifetime(ledger);
    writeJSON(ledgerPath, ledger);
}
// Convert the transient .wolf/hooks/_session.json shape into the stable token-ledger session shape.
// Reads count as estimated input tokens, writes count as estimated output tokens for dashboard charts.
function buildLedgerSession(session) {
    const reads = Object.entries(session.files_read ?? {}).map(([file, entry]) => {
        const readCount = Math.max(1, safeNumber(entry.count));
        return {
            file,
            tokens_estimated: safeNumber(entry.tokens),
            was_repeated: readCount > 1,
            anatomy_had_description: false,
            model: entry.model || session.model,
        };
    });
    const writes = (session.files_written ?? []).map((entry) => ({
        file: entry.file || "unknown",
        tokens_estimated: safeNumber(entry.tokens),
        action: entry.action || "edit",
        model: entry.model || session.model,
    }));
    const inputTokens = reads.reduce((sum, entry) => sum + entry.tokens_estimated, 0);
    const outputTokens = writes.reduce((sum, entry) => sum + entry.tokens_estimated, 0);
    return {
        id: session.session_end?.session_id || session.session_id || "unknown",
        started: session.started || session.session_end?.at || new Date().toISOString(),
        ended: session.session_end?.at || new Date().toISOString(),
        model: session.model,
        context_events: session.context_events ?? [],
        reads,
        writes,
        totals: {
            input_tokens_estimated: inputTokens,
            output_tokens_estimated: outputTokens,
            reads_count: reads.length,
            writes_count: writes.length,
            repeated_reads_blocked: safeNumber(session.repeated_reads_warned),
            anatomy_lookups: safeNumber(session.anatomy_hits) + safeNumber(session.anatomy_misses),
            anatomy_hits: safeNumber(session.anatomy_hits),
            anatomy_misses: safeNumber(session.anatomy_misses),
        },
    };
}
// Recalculate aggregate counters from sessions after every writeback.
// This keeps retries/idempotent replacements from double-counting reads, writes, or estimated tokens.
function recalculateLifetime(ledger) {
    const totalSessions = safeNumber(ledger.lifetime?.total_sessions);
    const estimatedSavings = safeNumber(ledger.lifetime?.estimated_savings_vs_bare_cli);
    const lifetime = createEmptyLedger().lifetime;
    for (const session of ledger.sessions) {
        lifetime.total_reads += safeNumber(session.totals?.reads_count);
        lifetime.total_writes += safeNumber(session.totals?.writes_count);
        lifetime.total_tokens_estimated +=
            safeNumber(session.totals?.input_tokens_estimated) + safeNumber(session.totals?.output_tokens_estimated);
        lifetime.repeated_reads_blocked += safeNumber(session.totals?.repeated_reads_blocked);
        lifetime.anatomy_hits += safeNumber(session.totals?.anatomy_hits);
        lifetime.anatomy_misses += safeNumber(session.totals?.anatomy_misses);
        const contextEvents = Array.isArray(session.context_events) ? session.context_events : [];
        lifetime.total_compactions = safeNumber(lifetime.total_compactions) + contextEvents.length;
        for (const event of contextEvents) {
            lifetime.context_peak_tokens = Math.max(safeNumber(lifetime.context_peak_tokens), safeNumber(event.context_tokens));
            lifetime.context_peak_usage_percent = Math.max(safeNumber(lifetime.context_peak_usage_percent), safeNumber(event.context_usage_percent));
        }
    }
    lifetime.total_sessions = totalSessions;
    lifetime.estimated_savings_vs_bare_cli = estimatedSavings;
    ledger.lifetime = lifetime;
}
function createEmptyLedger() {
    return {
        version: 1,
        created_at: new Date().toISOString(),
        lifetime: {
            total_tokens_estimated: 0,
            total_reads: 0,
            total_writes: 0,
            total_sessions: 0,
            anatomy_hits: 0,
            anatomy_misses: 0,
            repeated_reads_blocked: 0,
            estimated_savings_vs_bare_cli: 0,
        },
        sessions: [],
        daemon_usage: [],
        waste_flags: [],
        optimization_report: { last_generated: null, patterns: [] },
    };
}
// Older ledgers or partially written files may miss optional collections.
// Normalize them before mutation so hook failures do not prevent Cursor from ending cleanly.
function normalizeLedger(ledger) {
    const emptyLedger = createEmptyLedger();
    ledger.version = safeNumber(ledger.version) || emptyLedger.version;
    ledger.created_at = ledger.created_at || emptyLedger.created_at;
    ledger.lifetime = { ...emptyLedger.lifetime, ...(ledger.lifetime ?? {}) };
    ledger.sessions = Array.isArray(ledger.sessions) ? ledger.sessions : [];
    ledger.daemon_usage = Array.isArray(ledger.daemon_usage) ? ledger.daemon_usage : [];
    ledger.waste_flags = Array.isArray(ledger.waste_flags) ? ledger.waste_flags : [];
    ledger.optimization_report = ledger.optimization_report ?? emptyLedger.optimization_report;
}
main().catch(() => process.exit(0));
//# sourceMappingURL=session-end.js.map