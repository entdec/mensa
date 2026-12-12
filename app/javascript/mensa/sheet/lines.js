// JSON lines (one JSON value per line, as application/x-ndjson) read from a stream of bytes as they arrive.
// No DOM, so it can be tested in Node.

// Yields each line's value, parsed, as soon as the line is whole: a line split across chunks waits for the
// rest, a character's bytes split across chunks are decoded together. Blank lines are skipped; the last line
// needn't end in a newline. A line that isn't JSON throws its SyntaxError.
export async function * readLines (stream) {
  const reader = stream.getReader()
  const decoder = new TextDecoder()
  let buffer = ""
  let finished = false
  try {
    while (true) {
      const { done, value } = await reader.read()
      buffer += done ? decoder.decode() : decoder.decode(value, { stream: true })

      let start = 0
      let end
      while ((end = buffer.indexOf("\n", start)) >= 0) {
        const line = buffer.slice(start, end)
        start = end + 1
        if (line.trim() !== "") yield JSON.parse(line)
      }
      buffer = buffer.slice(start)

      if (done) break
    }
    finished = true
    if (buffer.trim() !== "") yield JSON.parse(buffer)
  } finally {
    // Left before the end (a line that isn't JSON, or the reader stopped): the rest isn't wanted
    if (!finished) reader.cancel().catch(() => {})
    reader.releaseLock()
  }
}

export default readLines
