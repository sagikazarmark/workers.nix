using Workerd = import "/workerd/workerd.capnp";

const config :Workerd.Config = (
  services = [
    (name = "hello", worker = (
      compatibilityDate = "2026-01-01",
      modules = [
        (name = "index.js", esModule = embed "index.js"),
        (name = "index_bg.wasm", wasm = embed "index_bg.wasm"),
      ],
    )),
    (name = "graph", worker = (
      compatibilityDate = "2026-01-01",
      modules = [
        (name = "index.js", esModule = embed "graph/index.js"),
        (name = "index_bg.js", esModule = embed "graph/index_bg.js"),
        (name = "index_bg.wasm", wasm = embed "graph/index_bg.wasm"),
        (name = "snippets/example/inline0.js", esModule = embed "graph/snippets/example/inline0.js"),
      ],
    )),
    (name = "legacy", worker = (
      compatibilityDate = "2026-01-01",
      modules = [
        (name = "index.js", esModule = embed "legacy/index.js"),
        (name = "worker/shim.mjs", esModule = embed "legacy/worker/shim.mjs"),
        (name = "worker/index.wasm", wasm = embed "legacy/worker/index.wasm"),
      ],
    )),
    (name = "test", worker = (
      compatibilityDate = "2026-01-01",
      bindings = [
        (name = "HELLO", service = "hello"),
        (name = "GRAPH", service = "graph"),
        (name = "LEGACY", service = "legacy"),
      ],
      modules = [(name = "test.js", esModule =
        "async function check(worker, expected) {"
        "  const response = await worker.fetch('https://example.test/');"
        "  const body = await response.text();"
        "  if (response.status !== 200 || body !== expected)"
        "    throw new Error(`${response.status}: ${body}`);"
        "}"
        "export default { async test(ctrl, env) {"
        "  await check(env.HELLO, 'Hello from Rust!');"
        "  await check(env.GRAPH, 'From snippet');"
        "  await check(env.LEGACY, 'Workspace member');"
        "} };"
      )],
    )),
  ],
);
