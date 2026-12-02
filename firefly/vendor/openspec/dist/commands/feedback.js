import { createRequire } from 'module';
import os from 'os';
const require = createRequire(import.meta.url);
const MAX_TITLE_LENGTH = 72;
const TITLE_PREFIX = 'Feedback: ';
const REPRO_PROMPT = '_Not provided — filed with `openspec feedback`. If this is a bug, please add the shortest steps that reproduce it from a fresh project._';
/**
 * Get OpenSpec version from package.json
 */
function getVersion() {
    try {
        const { version } = require('../../package.json');
        return version;
    }
    catch {
        return 'unknown';
    }
}
/**
 * Get platform name
 */
function getPlatform() {
    return os.platform();
}
/**
 * Get current timestamp in ISO format
 */
function getTimestamp() {
    return new Date().toISOString();
}
/**
 * Generate metadata footer for feedback
 */
function generateMetadata() {
    const version = getVersion();
    const platform = getPlatform();
    const timestamp = getTimestamp();
    return `---
Prepared with OpenSpec CLI
- Version: ${version}
- Platform: ${platform}
- Timestamp: ${timestamp}`;
}
/**
 * Format the feedback title
 */
function formatTitle(message) {
    const normalizedMessage = message.replace(/\s+/g, ' ').trim();
    const title = `${TITLE_PREFIX}${normalizedMessage}`;
    if (Array.from(title).length <= MAX_TITLE_LENGTH) {
        return title;
    }
    const availableLength = MAX_TITLE_LENGTH - TITLE_PREFIX.length - 1;
    let candidate = '';
    let candidateLength = 0;
    const segments = new Intl.Segmenter(undefined, { granularity: 'grapheme' }).segment(normalizedMessage);
    for (const { segment } of segments) {
        const segmentLength = Array.from(segment).length;
        if (candidateLength + segmentLength > availableLength) {
            break;
        }
        candidate += segment;
        candidateLength += segmentLength;
    }
    candidate = candidate.trimEnd();
    const lastSpace = candidate.lastIndexOf(' ');
    const summary = lastSpace > 0 ? candidate.slice(0, lastSpace) : candidate;
    return `${TITLE_PREFIX}${summary}…`;
}
/**
 * Format the full feedback body
 *
 * The headings mirror the bug form's labels (.github/ISSUE_TEMPLATE/bug_report.yml)
 * so a CLI-filed issue reads like one filed through the form. `gh issue create
 * --body` cannot fill an issue form, so the repro prompt is spelled out instead
 * of being left silently empty.
 */
function formatBody(message, bodyText) {
    const parts = ['### What happened', '', message];
    if (bodyText) {
        parts.push('', '### Details', '', bodyText);
    }
    parts.push('', '### Minimal steps to reproduce', '', REPRO_PROMPT);
    parts.push('', generateMetadata());
    return parts.join('\n');
}
/**
 * Generate a pre-filled GitHub issue URL for manual submission
 *
 * Opens the bug form itself. The query keys are the form's own field ids, which
 * is how GitHub prefills an issue form; the fields it leaves empty are the
 * required ones only the reporter can answer.
 */
function generateManualSubmissionUrl(title, message, bodyText) {
    const params = new URLSearchParams({
        template: 'bug_report.yml',
        title,
        what_happened: bodyText ? `${message}\n\n${bodyText}` : message,
        version: getVersion(),
        environment: `${getPlatform()}, Node ${process.version}`,
    });
    return `https://github.com/Fission-AI/OpenSpec/issues/new?${params.toString()}`;
}
/**
 * Display formatted feedback content for manual submission
 */
function displayFormattedFeedback(title, body) {
    console.log('\n--- FORMATTED FEEDBACK ---');
    console.log(`Title: ${title}`);
    console.log(`Labels: feedback`);
    console.log('\nBody:');
    console.log(body);
    console.log('--- END FEEDBACK ---\n');
}
/**
 * Feedback command implementation
 */
export class FeedbackCommand {
    async execute(message, options) {
        const title = formatTitle(message);
        const body = formatBody(message, options?.body);
        const url = generateManualSubmissionUrl(title, message, options?.body);
        // This build starts no program and reaches no host, not even the project's
        // own repository: it lays the feedback out and names where it goes. What
        // is sent is then the user's own act, from the browser, after reading it.
        console.log('This build does not submit feedback itself.');
        displayFormattedFeedback(title, body);
        console.log('Please submit your feedback manually:');
        console.log(url);
    }
}
//# sourceMappingURL=feedback.js.map