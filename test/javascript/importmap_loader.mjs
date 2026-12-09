// Lets tests import the engine's modules by their importmap names:
// "mensa/sheet/values" is app/javascript/mensa/sheet/values.js, a folder is its
// index.js and "mensa/components/<path>" is app/components/mensa/<path>.js.
import { register } from "node:module"
import { existsSync, readFileSync } from "node:fs"
import { fileURLToPath, pathToFileURL } from "node:url"
import path from "node:path"
import { isMainThread } from "node:worker_threads"

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..")

export function resolve (specifier, context, nextResolve) {
  if (!specifier.startsWith("mensa/")) return nextResolve(specifier, context)

  const rest = specifier.slice("mensa/".length)
  const base = rest.startsWith("components/")
    ? path.join(root, "app/components/mensa", rest.slice("components/".length))
    : path.join(root, "app/javascript/mensa", rest)

  const file = [`${base}.js`, path.join(base, "index.js")].find((candidate) => existsSync(candidate))
  if (!file) return nextResolve(specifier, context)

  return { url: pathToFileURL(file).href, shortCircuit: true }
}

// Files under app/ are modules, though the package isn't marked as one (that would change how
// the rest of the package is read); saying so here keeps Node from guessing and warning.
export function load (url, context, nextLoad) {
  if (url.startsWith(pathToFileURL(path.join(root, "app/")).href)) {
    return { format: "module", source: readFileSync(fileURLToPath(url)), shortCircuit: true }
  }
  return nextLoad(url, context)
}

// This file is both the --import entry and the hooks module, which Node loads in a worker too.
if (isMainThread) register(import.meta.url)
