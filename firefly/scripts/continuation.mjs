import fs from 'node:fs';

// A line of the answer is built from text the caller supplies. It holds at
// least one visible character, and it carries no line break, control or
// format character (zero-width ones included): one field never renders as
// two lines, and nothing in it can hide the line that follows.
const VISIBLE = /[^\s\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/u;
const INVISIBLE = /[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/u;

function hasText(value) {
  return typeof value === 'string' && VISIBLE.test(value);
}

// answerText <field> <value> <id> — text that enters a line of the answer.
function answerText(field, value, id) {
  if (!hasText(value)) throw new Error(`Missing ${field} for ${id}`);
  if (INVISIBLE.test(value)) throw new Error(`Refused character in ${field} for ${id}`);
  return value;
}

function validateStatus(entry, allowed, label) {
  if (!allowed.includes(entry?.status)) throw new Error(`Invalid status for ${label}`);
  if (['verified', 'waiting'].includes(entry.status) && !hasText(entry.evidence)) {
    throw new Error(`Missing evidence reference for ${label}`);
  }
  if (entry.status === 'blocked' && (!hasText(entry.reason) || !hasText(entry.owner))) {
    throw new Error(`Missing blocker reason or owner for ${label}`);
  }
}

function decideFinish({ required, conditions, workReady, dispatches }) {
  if (!Array.isArray(required) || required.length === 0 ||
      !required.every(id => typeof id === 'string' && /^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(id))) {
    throw new Error('Expected nonempty required condition IDs');
  }
  const requiredIds = new Set(required);
  if (requiredIds.size !== required.length) throw new Error('Duplicate required condition ID');
  if (!Array.isArray(conditions) || typeof workReady !== 'boolean') {
    throw new Error('Expected conditions and a workReady boolean');
  }
  validateStatus(dispatches, ['clear', 'waiting', 'blocked'], 'dispatches');

  const statuses = new Map();
  for (const condition of conditions) {
    const id = condition?.id;
    if (!requiredIds.has(id)) throw new Error(`Unknown condition ID: ${id}`);
    if (statuses.has(id)) throw new Error(`Duplicate condition ID: ${id}`);
    validateStatus(condition, ['ready', 'waiting', 'blocked', 'verified'], id);
    statuses.set(id, condition.status);
  }

  const conditionStatuses = new Set(statuses.values());
  if (workReady || conditionStatuses.has('ready')) return 'continue-work';
  if (statuses.size !== requiredIds.size) return 'reconcile-conditions';
  if (dispatches.status === 'waiting' || conditionStatuses.has('waiting')) return 'wait';
  if (dispatches.status === 'blocked' || conditionStatuses.has('blocked')) return 'escalate';
  return 'complete';
}

// ---- status: the inventory a status answer is built from -------------------
// Same input and same decision as the finish gate. The answer is the reverse
// of "is it all done": the count, then every required condition that is not
// verified, in the order of `required`, then the task items still unticked.
// A condition with no row is listed, never assumed done.

// statusOptions <options> <id> — the options that unlock a blocker: at least
// one, each with its action, its consequence and the one who can grant it.
function statusOptions(options, id) {
  if (!Array.isArray(options) || options.length === 0) {
    throw new Error(`Missing unlock options for ${id}`);
  }
  return options.map(option => {
    if (!['action', 'consequence', 'authorizer'].every(key => hasText(option?.[key]))) {
      throw new Error(`Invalid unlock option for ${id}`);
    }
    return {
      action: answerText('unlock option', option.action, id),
      consequence: answerText('unlock option', option.consequence, id),
      authorizer: answerText('unlock option', option.authorizer, id)
    };
  });
}

// statusBlocker <blocker> <id> — an established blocker: why, who decides,
// and the options that unlock it.
function statusBlocker(blocker, id) {
  return {
    reason: answerText('blocker reason', blocker?.reason, id),
    owner: answerText('blocker owner', blocker?.owner, id),
    options: statusOptions(blocker?.options, id)
  };
}

// statusEntry <condition> <id> — one unfinished condition with what the answer
// needs of it: the next action of a ready one, what a waiting one waits for,
// and, where a blocker is established on it, what unlocks it. A blocked
// condition owes its blocker to the finish gate already; a ready or a waiting
// one carries it under `blocker`.
function statusEntry(condition, id) {
  const entry = { id, status: condition.status };
  if (condition.status === 'ready') entry.next = answerText('next action', condition.next, id);
  if (condition.status === 'waiting') entry.evidence = answerText('evidence', condition.evidence, id);
  if (condition.status === 'blocked') entry.blocker = statusBlocker(condition, id);
  else if (condition.blocker !== undefined) entry.blocker = statusBlocker(condition.blocker, id);
  return entry;
}

// optionsLine <options> — the options as they read on a line of the answer.
function optionsLine(options) {
  return `options: ${options.map((option, index) =>
    `${index + 1}) ${option.action} — ${option.consequence} (authorized by ${option.authorizer})`).join('; ')}`;
}

// statusLine <entry> — the fixed wording of one line of the answer. An
// unfinished item is never called ready: the line says what is not finished.
function statusLine(entry) {
  const blocker = entry.blocker === undefined ? '' :
    `; blocker: ${entry.blocker.reason}; owner: ${entry.blocker.owner}; ${optionsLine(entry.blocker.options)}`;
  switch (entry.status) {
    case 'unreported': return `- ${entry.id}: no record behind it`;
    case 'ready': return `- ${entry.id}: not finished; next: ${entry.next}${blocker}`;
    case 'waiting': return `- ${entry.id}: not finished; waiting on ${entry.evidence}${blocker}`;
    case 'blocked': return `- ${entry.id}: blocked: ${entry.blocker.reason}; owner: ${entry.blocker.owner}; ${optionsLine(entry.blocker.options)}`;
    case 'unchecked': return `- ${entry.id}: ${entry.count} task items unticked in tasks.md`;
    default: throw new Error(`Unknown outstanding item: ${entry.id}`);
  }
}

// pendingLine <item> — ready work or a dispatch not yet reconciled is not finished either.
function pendingLine(item) {
  switch (item.id) {
    case 'ready-work': return '- further authorized work can run now';
    case 'dispatches': return item.status === 'waiting'
      ? `- in-flight dispatches: waiting on ${item.evidence}`
      : `- in-flight dispatches: blocked: ${item.reason}; owner: ${item.owner}` +
        (item.options === undefined ? '' : `; ${optionsLine(item.options)}`);
    default: throw new Error(`Unknown pending item: ${item.id}`);
  }
}

function decideStatus(input) {
  const gate = decideFinish(input);
  const unchecked = input.uncheckedTasks === undefined ? 0 : input.uncheckedTasks;
  if (!Number.isInteger(unchecked) || unchecked < 0) {
    throw new Error('Expected a non-negative integer for uncheckedTasks');
  }
  const byId = new Map(input.conditions.map(condition => [condition.id, condition]));
  const unfinished = [];
  const reply = [];
  for (const id of input.required) {
    if (byId.get(id)?.status === 'verified') continue;
    const entry = byId.has(id) ? statusEntry(byId.get(id), id) : { id, status: 'unreported' };
    unfinished.push(entry);
    reply.push(statusLine(entry));
  }
  const outstanding = [...unfinished];
  // Unticked task items are unfinished work too, whether or not every
  // condition is verified: an integrated task group whose items are not
  // ticked yet is a record that lags behind.
  if (unchecked > 0) {
    const entry = { id: 'unchecked-tasks', status: 'unchecked', count: unchecked };
    outstanding.push(entry);
    reply.push(statusLine(entry));
  }
  const decision = gate === 'complete' && unchecked > 0 ? 'continue-work' : gate;
  const dispatches = input.dispatches;
  const pending = [];
  if (input.workReady) pending.push({ id: 'ready-work', status: 'ready' });
  if (dispatches.status !== 'clear') {
    // A copy by name: no key of the caller's reaches the answer.
    const item = { id: 'dispatches', status: dispatches.status };
    if (dispatches.status === 'waiting') item.evidence = answerText('dispatch evidence', dispatches.evidence, 'dispatches');
    if (dispatches.status === 'blocked') {
      item.reason = answerText('dispatch reason', dispatches.reason, 'dispatches');
      item.owner = answerText('dispatch owner', dispatches.owner, 'dispatches');
      if (dispatches.options !== undefined) item.options = statusOptions(dispatches.options, 'dispatches');
    }
    pending.push(item);
  }
  reply.push(...pending.map(pendingLine));
  const verified = input.required.length - unfinished.length;
  reply.unshift(`${verified} of ${input.required.length} required conditions verified`);
  for (const id of input.required) {
    const condition = byId.get(id);
    if (condition?.status === 'verified') {
      reply.push(`- verified: ${id} — ${answerText('evidence', condition.evidence, id)}`);
    }
  }
  // One entry of the answer is one line.
  if (reply.some(line => INVISIBLE.test(line))) throw new Error('Refused character in the answer');
  return JSON.stringify({ complete: decision === 'complete', decision, verified, total: input.required.length, outstanding, pending, reply });
}

function decide(input) {
  if (input.kind === 'finish') return decideFinish(input);
  if (input.kind === 'status') return decideStatus(input);
  if (input.kind === 'dispatch') {
    const { host, savedReturn, obsolete, cancelSupported } = input;
    if (!['active', 'finished', 'unknown'].includes(host)) throw new Error('Invalid host status');
    if (host === 'active') return obsolete && cancelSupported ? 'cancel-and-wait' : 'wait';
    if (obsolete) return host === 'finished' ? 'close-obsolete' : 'reconcile';
    if (savedReturn) return 'collect-return';
    return host === 'finished' ? 'record-failure' : 'reconcile';
  }
  if (input.kind === 'recheck') {
    if (typeof input.key !== 'string' || !input.key || !Array.isArray(input.attempts) ||
        !['answers', 'missing'].includes(input.evidence)) throw new Error('Invalid recheck inputs');
    if (input.evidence === 'answers') return 'decide-from-evidence';
    return input.attempts.includes(input.key) ? 'escalate' : 'rerun';
  }
  if (input.kind === 'blocked-path') {
    const { alternativeReady, independentReady } = input;
    if (typeof alternativeReady !== 'boolean' || typeof independentReady !== 'boolean') {
      throw new Error('Expected booleans for ready alternatives and independent work');
    }
    if (independentReady) return 'continue-independent';
    if (alternativeReady) return 'try-alternative';
    return 'escalate';
  }
  throw new Error('Expected finish, status, dispatch, recheck or blocked-path inputs');
}

// ---- the finish gate as arguments ------------------------------------------
// The recorder holds the inputs of one finish-gate run as its own options, and
// a shell cannot hand them over as JSON. `--gate` takes them as the recorder
// validated them and decides by the same function:
//   --gate --required <id,id,...> --dispatches <clear|waiting|blocked>
//         [--work-ready <yes|no>] [--condition "<id>:<status>[:<text>]"]...
// The text of a verified or a waiting condition is its evidence. The text of
// a blocked condition is `<missing condition>|<owner>`. A waiting or a blocked
// dispatch state is read with the phrase `not named on the row`: the row
// carries the state alone, and the decision depends on the states.

const NOT_NAMED = 'not named on the row';

function gateFrom(args) {
  const named = name => (args.includes(name) ? args[args.indexOf(name) + 1] : undefined);
  const required = named('--required');
  const dispatches = named('--dispatches');
  const workReady = named('--work-ready') ?? 'no';
  if (typeof required !== 'string' || !['clear', 'waiting', 'blocked'].includes(dispatches)) {
    throw new Error('Expected --required <id,id,...> and --dispatches <clear|waiting|blocked>');
  }
  if (!['yes', 'no'].includes(workReady)) throw new Error('Expected --work-ready <yes|no>');
  const conditions = [];
  for (let index = 0; index < args.length; index += 1) {
    if (args[index] !== '--condition') continue;
    const [id, status, ...text] = String(args[index + 1]).split(':');
    const evidence = text.join(':');
    // Everything after the id and the status is the text, colons included.
    conditions.push(status === 'blocked'
      ? { id, status, reason: evidence.split('|')[0], owner: evidence.includes('|') ? evidence.slice(evidence.indexOf('|') + 1) : NOT_NAMED }
      : { id, status, evidence });
  }
  const dispatch = { status: dispatches };
  if (dispatches === 'waiting') dispatch.evidence = NOT_NAMED;
  if (dispatches === 'blocked') { dispatch.reason = NOT_NAMED; dispatch.owner = NOT_NAMED; }
  return { required: required.split(','), conditions, workReady: workReady === 'yes', dispatches: dispatch };
}

try {
  if (process.argv.includes('--gate')) console.log(decideFinish(gateFrom(process.argv.slice(2))));
  else console.log(decide(JSON.parse(fs.readFileSync(0, 'utf8'))));
} catch (error) {
  console.error(`firefly continuation: ${error.message}`);
  process.exitCode = 1;
}
