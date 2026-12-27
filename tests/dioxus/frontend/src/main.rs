use dioxus::prelude::*;
use gloo_net::http::Request;
use shared::GREETING_PATH;

async fn greet(name: String) -> Result<String, gloo_net::Error> {
    let response = Request::post(GREETING_PATH).body(name)?.send().await?;
    response.text().await
}

fn main() {
    dioxus::launch(|| {
        let mut name = use_signal(String::new);
        let mut greeting = use_signal(String::new);
        rsx! {
            input {
                placeholder: "Your name",
                oninput: move |event| name.set(event.value()),
            }
            button {
                onclick: move |_| async move {
                    greeting.set(greet(name()).await.unwrap_or_else(|err| err.to_string()));
                },
                "Greet"
            }
            output { "{greeting}" }
        }
    });
}
