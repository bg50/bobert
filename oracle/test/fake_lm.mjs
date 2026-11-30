// fake_lm.mjs - a scripted stand-in for LM Studio, for testing the Oracle
// without a GPU or minutes of model thinking.
//
//   node fake_lm.mjs <script.json> <requests.jsonl>
//
// script.json is a list of replies, served one per request, in order:
//   [{ "thinking": "...", "answer": "..." }, ...]
// Each request body is appended to requests.jsonl, so a test can check what
// the Oracle actually sent (for example, that a compiler error reached the
// model). Prints "listening <port> <pid>" once ready.
//
// Replies are streamed the way LM Studio streams them: server-sent events
// with reasoning in `delta.reasoning_content`, the answer in
// `delta.content`, then a finish reason, a usage record and `[DONE]`. Events
// are cut into small pieces and sent with pauses, so the Oracle's reader has
// to reassemble events split across socket reads.
import fs from "node:fs";
import http from "node:http";

const [scriptPath, logPath] = process.argv.slice(2);
const replies = JSON.parse(fs.readFileSync(scriptPath, "utf8"));
let next = 0;

const pieces = (s, n) => (s.match(new RegExp(`[\\s\\S]{1,${n}}`, "g")) ?? []);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const server = http.createServer(async (req, res) => {
  let body = "";
  for await (const chunk of req) body += chunk;
  fs.appendFileSync(logPath, body.replace(/\n/g, " ") + "\n");

  const reply = replies[next++];
  if (!reply) {
    res.writeHead(500, { "content-type": "application/json" });
    res.end(JSON.stringify({ error: `the script has only ${replies.length} replies` }));
    return;
  }
  res.writeHead(200, { "content-type": "text/event-stream" });
  const events = [
    ...pieces(reply.thinking ?? "", 9).map((t) => ({ choices: [{ delta: { reasoning_content: t } }] })),
    ...pieces(reply.answer, 11).map((t) => ({ choices: [{ delta: { content: t } }] })),
    { choices: [{ delta: {}, finish_reason: "stop" }] },
    { choices: [], usage: { completion_tokens: 42, completion_tokens_details: { reasoning_tokens: 7 } } },
  ];
  const stream = events.map((e) => `data: ${JSON.stringify(e)}\n\n`).join("") + "data: [DONE]\n\n";
  // Cut the byte stream at arbitrary places, not at event boundaries.
  for (const part of pieces(stream, 37)) {
    res.write(part);
    await sleep(1);
  }
  res.end();
});

server.listen(0, "127.0.0.1", () => console.log(`listening ${server.address().port} ${process.pid}`));
