import { test } from "node:test"
import assert from "node:assert/strict"
import { readLines } from "mensa/sheet/lines"

// A stream of the given chunks: strings are encoded as UTF-8, byte arrays kept.
function stream (...chunks) {
  const encoder = new TextEncoder()
  return new ReadableStream({
    start (controller) {
      for (const chunk of chunks) controller.enqueue(typeof chunk === "string" ? encoder.encode(chunk) : chunk)
      controller.close()
    }
  })
}

async function all (stream) {
  const lines = []
  for await (const line of readLines(stream)) lines.push(line)
  return lines
}

test("a line split across chunks is read once it's whole", async () => {
  assert.deepEqual(await all(stream('{"total"', ': 3}\n{"rows": [', "[1]]}\n")), [{ total: 3 }, { rows: [[1]] }])
})

test("several lines in one chunk are each read", async () => {
  assert.deepEqual(await all(stream('{"a": 1}\n{"a": 2}\n{"a": 3}\n')), [{ a: 1 }, { a: 2 }, { a: 3 }])
})

test("a character of several bytes split across chunks is read whole", async () => {
  const bytes = new TextEncoder().encode('{"text": "café €"}\n')
  const at = bytes.indexOf(0xe2) + 1 // inside the euro sign's three bytes
  assert.deepEqual(await all(stream(bytes.slice(0, at), bytes.slice(at))), [{ text: "café €" }])
})

test("a last line without a newline is read", async () => {
  assert.deepEqual(await all(stream('{"a": 1}\n{"a": 2}')), [{ a: 1 }, { a: 2 }])
})

test("blank lines are skipped", async () => {
  assert.deepEqual(await all(stream('\n{"a": 1}\r\n\n  \n{"a": 2}\n\n')), [{ a: 1 }, { a: 2 }])
})

test("a line that isn't JSON throws", async () => {
  await assert.rejects(all(stream('{"a": 1}\n{"a": \n')), SyntaxError)
})
