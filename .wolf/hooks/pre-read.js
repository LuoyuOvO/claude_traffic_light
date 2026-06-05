import * as path from "node:path";
import { getWolfDir, ensureWolfDir, readJSON, writeJSON, findAnatomyEntryForPath, readStdin, normalizePath } from "./shared.js";
async function main() {
    ensureWolfDir();
    const wolfDir = getWolfDir();
    const hooksDir = path.join(wolfDir, "hooks");
    const sessionFile = path.join(hooksDir, "_session.json");
    const raw = await readStdin();
    let input;
    try {
        input = JSON.parse(raw);
    }
    catch {
        process.exit(0);
        return;
    }
    const filePath = input.file_path ?? input.tool_input?.file_path ?? input.tool_input?.path ?? "";
    if (!filePath) {
        process.exit(0);
        return;
    }
    const normalizedFile = normalizePath(filePath);
    // Skip tracking for .wolf/ internal files — they're infrastructure, not project files.
    // Counting them inflates anatomy miss rates since .wolf/ is excluded from anatomy scanning.
    const projectDir = normalizePath(process.env.CLAUDE_PROJECT_DIR || input.cwd || process.cwd());
    const relToProject = normalizedFile.startsWith(projectDir)
        ? normalizedFile.slice(projectDir.length).replace(/^\//, "")
        : "";
    if (relToProject.startsWith(".wolf/") || relToProject.startsWith(".wolf\\")) {
        process.exit(0);
        return;
    }
    const session = readJSON(sessionFile, {
        session_id: "", files_read: {}, anatomy_hits: 0, anatomy_misses: 0,
        repeated_reads_warned: 0,
    });
    if (input.model) {
        session.model = input.model;
    }
    // Check if already read this session
    if (session.files_read[normalizedFile]) {
        const prev = session.files_read[normalizedFile];
        process.stderr.write(`⚡ OpenWolf: ${path.basename(normalizedFile)} was already read this session (~${prev.tokens} tokens). Consider using your existing knowledge of this file.\n`);
        session.files_read[normalizedFile].count++;
        session.repeated_reads_warned++;
        writeJSON(sessionFile, session);
        process.exit(0);
        return;
    }
    // Check only the main index plus the matching anatomy shard for this file.
    const match = findAnatomyEntryForPath(wolfDir, normalizedFile, projectDir);
    const found = Boolean(match);
    if (match) {
        process.stderr.write(`📋 OpenWolf anatomy: ${match.file} — ${match.description} (~${match.tokens} tok)\n`);
    }
    if (found) {
        session.anatomy_hits++;
    }
    else {
        session.anatomy_misses++;
    }
    // Record initial read entry (tokens will be updated in post-read)
    session.files_read[normalizedFile] = {
        count: 1,
        tokens: 0,
        first_read: new Date().toISOString(),
    };
    writeJSON(sessionFile, session);
    process.exit(0);
}
main().catch(() => process.exit(0));
//# sourceMappingURL=pre-read.js.map