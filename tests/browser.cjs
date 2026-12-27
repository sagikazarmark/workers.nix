const assert = require("node:assert/strict");
const { unstable_dev } = require(process.argv[2]);
const { chromium } = require(process.argv[3]);

async function test() {
  const server = await unstable_dev("worker/index.js", {
    config: "wrangler.toml",
    ip: "127.0.0.1",
    port: 0,
    local: true,
    experimental: { disableExperimentalWarning: true, disableDevRegistry: true },
  });
  let browser;
  try {
    const origin = `http://${server.address}:${server.port}`;
    browser = await chromium.launch();
    const page = await browser.newPage({ baseURL: origin });
    page.on("pageerror", (error) => console.error(error));
    page.on("requestfailed", (request) => console.error(request.url(), request.failure()));
    const home = await page.goto("/");
    assert.equal(home.status(), 200);

    // Both Wasm modules must run: the UI sends the entered name to the Worker
    // and renders the response. Repeat to catch stale state on either side.
    for (const name of ["Nix", "Zoë & 世界"]) {
      await page.getByPlaceholder("Your name").fill(name);
      const [response] = await Promise.all([
        page.waitForResponse(`${origin}/api/greeting`),
        page.getByRole("button", { name: "Greet" }).click(),
      ]);
      assert.equal(response.request().method(), "POST");
      assert.equal(response.status(), 200);
      const body = await response.text();
      assert.equal(body, `Hello, ${name}!`);
      await page.getByText(body, { exact: true }).waitFor();
    }

    assert.equal((await page.request.get("/api/greeting")).status(), 405);
    assert.equal((await page.request.get("/api/missing")).status(), 404);
  } finally {
    await browser?.close();
    await server.stop();
  }
}

test().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
