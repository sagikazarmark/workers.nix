use shared::GREETING_PATH;
use worker::*;

#[event(fetch)]
async fn fetch(mut request: Request, _env: Env, _ctx: Context) -> Result<Response> {
    if request.path() != GREETING_PATH {
        return Response::error("Not found", 404);
    }
    if request.method() != Method::Post {
        return Response::error("POST required", 405);
    }
    Response::ok(format!("Hello, {}!", request.text().await?))
}
