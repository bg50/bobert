# Project Instructions

## Commit As You Go - ESSENTIAL

**Commit in logical chunks while working, not in one pile at the end.**

- One commit per coherent step: a module and what it needs to compile, a
  fix, a test suite, a docs change. If a commit message needs "and" twice,
  split it.
- Commit as soon as a chunk typechecks and its tests pass. Do not leave
  finished work uncommitted while starting the next piece.
- Stage files by name (see Git Staging Rules below) and link each commit to
  the decision graph (`--commit HEAD`, see below).
- Never commit build output or caches (`.march/`, `build/`, `*.ll`, `*.bin`);
  `.gitignore` covers them. Check `git status` before staging.

## What Bobert Is

An operating system written in March (https://march-lang.org) that runs in
WebAssembly, inspired by TempleOS but reflective rather than religious: a
place to rethink how we work with machines now that LLMs are everywhere.
Settled so far (details and reasons are in the decision graph):

- **The shell is the language.** You work in March. The **Oracle**, a local
  LLM, is the lens into every action: write a `doc` comment and a
  signature, watch the function stream in, judge it as real code.
- **The compiler is the referee.** March's types, capabilities, refinements
  and property tests decide what is accepted, through hooks the model
  cannot skip. Oracle-written modules are `cap verified`.
- **DolDoc-style documents** are to be replicated (not built yet).
- **Target machine:** M5 MacBook Air, 32 GB unified memory, fanless. The
  Oracle runs natively beside the compiler; the OS will run in a browser.
  It will eventually be embedded on the owner's blog.

## Models: American Only - HARD RULE

**Only use or download models made by American labs. Never download or run
a Chinese-made model, for any reason, ever**, including anything
fine-tuned, merged or repackaged from one. Models from other non-US labs
are excluded too. Confirm a model's maker before any download or load; if
it cannot be confirmed, ask. A user hook enforces part of this.

The Oracle's model is **Gemma 4 26B-A4B IT** (Google), the 4-bit MLX build
in LM Studio (`google/gemma-4-26b-a4b`), served at `127.0.0.1:1234`. Load it
with its full context: `lms load google/gemma-4-26b-a4b -c 262144 --gpu max`.
Do not cap its output tokens: it reasons for thousands of tokens first.

## Layout

| Path | What |
|------|------|
| `oracle/` | The Oracle harness, native March (see `oracle/lib/*.march` headers) |
| `oracle/oracle` | Launcher: no arguments opens the shell; `oracle/oracle [--yes] name.stub` runs one stub |
| `~/.bobert/sessions/<time>/` | Each shell session: its stubs, the modules written, `session.log` |
| `oracle/primer.md`, `oracle/properties.md` | What the model is told about March |
| `oracle/test/` | `pure_test.march` (no model), `hooks_test.march` (runs the compiler) |
| `experiments/wasm-kernel/` | Early wasm kernel probe, kept as a record; does not build (see its README) |

Run the tests:

```bash
cd oracle
MARCH_LIB_PATH=lib march test/pure_test.march
MARCH_LIB_PATH=lib march test/hooks_test.march --args path/to/some.stub
test/view_props.sh    # properties of the diff and the highlighter
test/e2e.sh           # the whole loop against a scripted model, ~1 min, no GPU
test/shell_smoke.sh   # the shell in a pseudo-terminal, ~2 min, no GPU
MARCH_LIB_PATH=lib march test/vi_test.march      # the prompt's editor
MARCH_LIB_PATH=lib march test/view_test.march    # folding and unread tracking
MARCH_LIB_PATH=lib march test/repair_test.march  # the repair rules
```

## March: Toolchain

- `march` and `forge` live in `~/.march/bin` (v0.8.0). Put it on `PATH`:
  `forge test` shells out to a bare `march` and fails with exit 127 without it.
- Interpret: `march file.march`. Typecheck: `march --check file.march`.
  Program arguments: `march file.march --args a b` (argv is `[file, a, b]`).
- Sibling modules resolve through `MARCH_LIB_PATH=dir`: module `RunLengths`
  is found in `dir/run_lengths.march`. `import RunLengths` brings its names
  into scope unqualified.
- `march --check-json` prints one JSON diagnostic per line. Its exit code is
  unreliable (1 for a parse error, **0 for a type error**): judge by each
  diagnostic's `severity`.
- **`Process.run` does not capture stderr** in 0.8.0, despite its docs: the
  child's stderr goes to the terminal. Run through
  `sh -c 'exec "$0" "$@" 2>&1'` to capture it (see `Tools.run_merged`).
- wasm targets need a clang with a wasm backend: wasi-sdk 34 is unpacked at
  `~/.local/share/wasi-sdk-34.0-arm64-macos` (set `WASI_SDK_PATH`). March
  0.8.0's freestanding wasm runtime is missing symbols and has no-op stubs
  for several `String` functions; see `experiments/wasm-kernel/`.

## March: Language Gotchas (all hit in practice)

- **No `else if` chain without nested `end`s.** Use subject-less
  `match do  cond -> ...  _ -> ...  end` for three or more branches.
- **No `then`, no `let ... in`, no loops, no mutation.** Helpers are
  separate `fn`s; iterate with recursion or `List` functions.
- **Recursion should be tail recursion** (accumulator plus `List.reverse`);
  the checker flags non-tail calls.
- **`fn (a, b) -> ...` is a two-argument lambda, not a tuple pattern.** To
  take a pair: `fn pair -> do let (a, b) = pair ... end`.
- **Multi-line lambda bodies need `do ... end`:** `fn x -> do ... end`.
  `fn x -> ... end)` without the `do` is a syntax error.
- **Output is a capability.** `println`/`IO.write` return
  `Result((), CapError)`. As a statement line that is fine; anywhere a value
  is expected, wrap it: `Authority.ignore(println(s))`.
- **Function values taken from data structures are untraceable** by the
  capability analysis (`cap_bound`). Pass functions as parameters or
  dispatch on a named variant; do not keep closures in lists or records
  and call them.
- **One broken file breaks its neighbours.** Module lookup through
  `MARCH_LIB_PATH` loads the other files in that directory, so a file that
  fails to check makes every entry beside it report its errors.
- **Do not reuse Prelude names** (`show`, `print`, ...) for your own
  functions (`prelude_collision`).
- **Type names share one global namespace** with the whole stdlib:
  `Style`, `Mode`, `Key`, `Outcome`, `Step`, `Verdict` are taken. Prefix
  yours (`LineStyle`, `ViKey`). `init` and `with` are keywords.
- **No field access on a call's result** (`f(x).field`): bind it first.
- **Constructor names collide across the stdlib.** `Head`, `Accept`,
  `Stopped` already exist; pick distinct names to avoid
  `ambiguous_constructor`.
- A lambda containing a `match`, nested inside another `match` arm, can fail
  to parse; move it into its own function.
- Strings: bind a `let` before interpolating anything like `${f().field}`.
  `${` inside any string literal interpolates; write `\${` for the text.
  `\x1b` escapes work; `\u{...}` does not.
- Capability calls return `Result(Result(T, E), CapError)`: handle both layers.

## March: Guarantees and Testing

- **Refinements are only proofs when the solver decides them.** By default
  an obligation it cannot decide (division, `%` in guards) passes with a
  `refinement_unverified` hint, and wrong code can get through that way.
  Add `cap verified` to a module to make every undecided obligation an
  error. The REPL does not check refinements at all.
- **Put a bounds guard right beside each `Array.get`.** The checker proves
  `if i >= 0 && i < Array.length(v) do Array.get(v, i) else d end`, but not
  a guard in a caller or a length passed in as a parameter. One guarded
  accessor per module (see `oracle/lib/diff.march`) makes `cap verified`
  reachable.
- **Use property-based testing from the start.** `Check.all(gen, fn x -> bool)`
  with `Gen.int`, `Gen.list`, `Gen.tuple2`, ...: 100 runs, failures shrunk to
  a minimal input with a replay seed. Write properties as `test "..." do ...
  end` blocks; run with `forge test` or `march --test --compile -o bin f.march`.
- **Keep tests in their own module.** `Check` needs `IO.Clock` and
  `IO.Process`; declaring those on the module under test would grant them
  to the code being tested. The test module declares them and `import`s the
  code's module.
- **One round-trip property is not enough.** One passed an implementation
  that never collapsed anything; pair round trips with invariants or a
  reference implementation.
- Read the compiler's errors: they name the call path, the offending value,
  and usually a fix (`forge fix` applies it).

<!-- deciduous:start -->
## Decision Graph Workflow

**THIS IS MANDATORY. Log decisions IN REAL-TIME, not retroactively.**

### Available Slash Commands

| Command | Purpose |
|---------|---------|
| `/decision` | Manage decision graph - add nodes, link edges, sync |
| `/recover` | Recover context from decision graph on session start |
| `/work` | Start a work transaction - creates goal node before implementation |
| `/document` | Generate comprehensive documentation for a file or directory |
| `/build-test` | Build the project and run the test suite |
| `/serve-ui` | Start the decision graph web viewer |
| `/decision-graph` | Build a decision graph from commit history |
| `/sync` | Multi-user sync - pull events, rebuild, push |

### Available Skills

| Skill | Purpose |
|-------|---------|
| `/pulse` | Map current design as decisions (Now mode) |
| `/narratives` | Understand how the system evolved (History mode) |
| `/archaeology` | Transform narratives into queryable graph |

### The Node Flow Rule - CRITICAL

The canonical flow through the decision graph is:

```
goal -> options -> decision -> actions -> outcomes
```

- **Goals** lead to **options** (possible approaches to explore)
- **Options** lead to a **decision** (choosing which option to pursue)
- **Decisions** lead to **actions** (implementing the chosen approach)
- **Actions** lead to **outcomes** (results of the implementation)
- **Observations** attach anywhere relevant
- Goals do NOT lead directly to decisions -- there must be options first
- Options do NOT come after decisions -- options come BEFORE decisions
- Decision nodes should only be created when an option is actually chosen, not prematurely

### The Core Rule

```
BEFORE you do something -> Log what you're ABOUT to do
AFTER it succeeds/fails -> Log the outcome
CONNECT immediately -> Link every node to its parent
AUDIT regularly -> Check for missing connections
```

Through the MCP tools, create and link in one call: `add_node` with
`parent_id` set to the node it belongs under. Never send `add_edge` in the
same batch as the `add_node` whose id it needs: the id does not exist yet,
and whatever stands in for it (a placeholder, a guess) is refused.

### Behavioral Triggers - MUST LOG WHEN:

| Trigger | Log Type | Example |
|---------|----------|---------|
| User asks for a new feature | `goal` **with -p** | "Add dark mode" |
| Exploring possible approaches | `option` | "Use Redux for state" |
| Choosing between approaches | `decision` | "Choose state management" |
| About to write/edit code | `action` | "Implementing Redux store" |
| Something worked or failed | `outcome` | "Redux integration successful" |
| Notice something interesting | `observation` | "Existing code uses hooks" |

### What NOT to Log - CRITICAL

**The decision graph records the USER'S project decisions, not your internal process.**

Nodes should capture what the user is building, choosing, and accomplishing. Do NOT create nodes for your own thinking, planning, or tooling steps.

**DO NOT create nodes for:**
- Reading/exploring the codebase ("Analyzing project structure", "Reading config files")
- Your planning process ("Planning implementation approach", "Evaluating options internally")
- Tool usage ("Running tests to check status", "Checking git log")
- Context gathering ("Understanding existing auth code", "Reviewing PR comments")
- Meta-commentary ("Starting work on this task", "Preparing to implement")

**DO create nodes for:**
- What the user asked for (goals)
- Concrete approaches being considered (options)
- Choices made between approaches (decisions)
- Code being written or changed (actions)
- Results of implementation (outcomes)
- Technical findings that affect decisions (observations)

**Rule of thumb:** If a node describes something the user would put on a project timeline or in a PR description, log it. If it describes your internal process of reading and thinking, don't.

### Document Attachments

Attach files (images, PDFs, diagrams, specs, screenshots) to decision graph nodes for rich context.

```bash
# Attach a file to a node
deciduous doc attach <node_id> <file_path>
deciduous doc attach <node_id> <file_path> -d "Architecture diagram"
deciduous doc attach <node_id> <file_path> --ai-describe

# List documents
deciduous doc list              # All documents
deciduous doc list <node_id>    # Documents for a specific node

# Manage documents
deciduous doc show <doc_id>     # Show document details
deciduous doc describe <doc_id> "Updated description"
deciduous doc describe <doc_id> --ai   # AI-generate description
deciduous doc open <doc_id>     # Open in default application
deciduous doc detach <doc_id>   # Soft-delete (recoverable)
deciduous doc gc                # Remove orphaned files from disk
```

**When to suggest document attachment:**

| Situation | Action |
|-----------|--------|
| User shares an image or screenshot | Ask: "Want me to attach this to the current goal/action node?" |
| User references an external document | Ask: "Should I attach a copy to the decision graph?" |
| Architecture diagram is discussed | Suggest attaching it to the relevant goal node |
| Files not in the project are dropped in | Attach to the most relevant active node |

**Do NOT aggressively prompt for documents.** Only suggest when files are directly relevant to a decision node. Files are stored in `.deciduous/documents/` with content-hash naming for deduplication.

### CRITICAL: Capture VERBATIM User Prompts

**Prompts must be the EXACT user message, not a summary.** When a user request triggers new work, capture their full message word-for-word.

**BAD - summaries are useless for context recovery:**
```bash
# DON'T DO THIS - this is a summary, not a prompt
deciduous add goal "Add auth" -p "User asked: add login to the app"
```

**GOOD - verbatim prompts enable full context recovery:**
```bash
# Use --prompt-stdin for multi-line prompts
deciduous add goal "Add auth" -c 90 --prompt-stdin << 'EOF'
I need to add user authentication to the app. Users should be able to sign up
with email/password, and we need OAuth support for Google and GitHub. The auth
should use JWT tokens with refresh token rotation.
EOF

# Or use the prompt command to update existing nodes
deciduous prompt 42 << 'EOF'
The full verbatim user message goes here...
EOF
```

**When to capture prompts:**
- Root `goal` nodes: YES - the FULL original request
- Major direction changes: YES - when user redirects the work
- Routine downstream nodes: NO - they inherit context via edges

**Updating prompts on existing nodes:**
```bash
deciduous prompt <node_id> "full verbatim prompt here"
cat prompt.txt | deciduous prompt <node_id>  # Multi-line from stdin
```

Prompts are viewable in the web viewer.

### CRITICAL: Maintain Connections

**The graph's value is in its CONNECTIONS, not just nodes.**

| When you create... | IMMEDIATELY link to... |
|-------------------|------------------------|
| `outcome` | The action that produced it |
| `action` | The decision that spawned it |
| `decision` | The option(s) it chose between |
| `option` | Its parent goal |
| `observation` | Related goal/action |
| `revisit` | The decision/outcome being reconsidered |

**Root `goal` nodes are the ONLY valid orphans.**

### Quick Commands

```bash
deciduous add goal "Title" -c 90 -p "User's original request"
deciduous add action "Title" -c 85
deciduous link FROM TO -r "reason"  # DO THIS IMMEDIATELY!
deciduous serve   # View live (auto-refreshes every 30s)
deciduous sync    # Reconcile .deciduous/graph.json with teammates

# Metadata flags
# -c, --confidence 0-100   Confidence level
# -p, --prompt "..."       Store the user prompt (use when semantically meaningful)
# -f, --files "a.rs,b.rs"  Associate files
# -b, --branch <name>      Git branch (auto-detected)
# --commit <hash|HEAD>     Link to git commit (use HEAD for current commit)
# --date "YYYY-MM-DD"      Backdate node (for archaeology)

# Branch filtering
deciduous nodes --branch main
deciduous nodes -b feature-auth
```

### CRITICAL: Link Commits to Actions/Outcomes

**After every git commit, link it to the decision graph!**

```bash
git commit -m "feat: add auth"
deciduous add action "Implemented auth" -c 90 --commit HEAD
deciduous link <goal_id> <action_id> -r "Implementation"
```

The `--commit HEAD` flag captures the commit hash and links it to the node. The web viewer will show commit messages, authors, and dates.

### Branch-Based Grouping

Nodes are auto-tagged with the current git branch. Configure in `.deciduous/config.toml`:
```toml
[branch]
main_branches = ["main", "master"]
auto_detect = true
```

### Audit Checklist (Before Every Sync)

1. Does every **outcome** link back to what caused it?
2. Does every **action** link to why you did it?
3. Any **dangling outcomes** without parents?

### Git Staging Rules - CRITICAL

**NEVER use broad git add commands that stage everything:**
- ❌ `git add -A` - stages ALL changes including untracked files
- ❌ `git add .` - stages everything in current directory
- ❌ `git add -a` or `git commit -am` - auto-stages all tracked changes
- ❌ `git add *` - glob patterns can catch unintended files

**ALWAYS stage files explicitly by name:**
- ✅ `git add src/main.rs src/lib.rs`
- ✅ `git add Cargo.toml Cargo.lock`
- ✅ `git add .claude/commands/decision.md`

**Why this matters:**
- Prevents accidentally committing sensitive files (.env, credentials)
- Prevents committing large binaries or build artifacts
- Forces you to review exactly what you're committing
- Catches unintended changes before they enter git history

### Session Start Checklist

```bash
deciduous check-update    # Update needed? Run 'deciduous update' if yes
                          # (auto-checked every 24h if auto-update is on)
deciduous nodes           # What decisions exist?
deciduous edges           # How are they connected? Any gaps?
deciduous doc list        # Any attached documents to review?
deciduous board read --unanswered <label>  # parallel agents: anything waiting for you?
git status                # Current state
```

### Parallel Agents: The Message Board

When more than one agent works at once, coordinate through deciduous, never through a scratch or markdown file. A file has no ids to answer, no way to ask what is waiting for you, and it is gone with the worktree it was written in.

- **Post** interface changes, questions and answers: `post_message` (MCP) or `deciduous board post --as <your-label> -s "subject" -m "body"`. Address other agents with `@label`.
- **Read** what is waiting for you: `read_messages` with `unanswered_for: "<your-label>"`, or `deciduous board read --unanswered <your-label>`. Do it at start, before touching a file another agent may be changing, and before finishing.
- **Reply** with `reply_to: <id>` (`--reply-to <id>`). A reply is what takes a question off the asker's list; a new post does not.

One board serves every git worktree of the repository, or the server when the project has a `[remote]`. Messages are not graph nodes: not in `graph.json`, not exported, not synced. With `DECIDUOUS_AGENT_LABEL` set in a session's environment, `board post` uses it for `--as`, and the `board-mentions.sh` hook shows that label's unanswered messages at session start and as new ones arrive.

### Multi-User Sync

The graph is shared through one file, `.deciduous/graph.json`, committed with the code. It is written automatically on every change.

```bash
deciduous sync            # after git pull: import teammates' records, export yours
deciduous sync --check    # what is pending? (exit 1 if anything)
git add .deciduous/graph.json  # before git push
```

Local node ids differ per machine. To link to a teammate's node, use its change_id prefix (the CHANGE column in `deciduous nodes`): `deciduous link a1b2c3d4 <id> -r "..."`. Concurrent edits merge record by record through a git merge driver; if the file ever shows conflict markers, `deciduous sync` merges it.
<!-- deciduous:end -->
