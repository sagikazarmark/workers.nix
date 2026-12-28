use worker::*;

#[cfg(any(feature = "unwanted", not(feature = "greet"), not(feature = "extra")))]
compile_error!("expected only the features passed by buildWorker");

#[cfg(not(worker_build_flag))]
compile_error!("build.rustflags was ignored");

#[event(fetch)]
async fn fetch(_request: Request, _env: Env, _ctx: Context) -> Result<Response> {
    Response::ok("Workspace member")
}
