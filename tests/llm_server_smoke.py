#!/usr/bin/env python3
"""Exercise a running MiniLLM CLI or desktop server with a real GGUF model."""

import argparse
import http.client
import json
import os
from urllib.parse import quote, urlsplit


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--url", default="http://127.0.0.1:8080/v1")
    parser.add_argument("--model")
    args = parser.parse_args()
    url = urlsplit(args.url)
    if url.scheme != "http" or not url.hostname:
        parser.error("--url must be an HTTP base URL")
    connection = http.client.HTTPConnection(url.hostname, url.port, timeout=120)
    prefix = url.path.rstrip("/")
    key = os.environ.get("MINILLM_API_KEY")
    headers = {"Authorization": f"Bearer {key}"} if key else {}

    def request(method, endpoint, expected_status=200, payload=None, authenticated=True):
        body = None if payload is None else json.dumps(payload, ensure_ascii=False).encode("utf-8")
        request_headers = headers.copy() if authenticated else {}
        if body is not None:
            request_headers["Content-Type"] = "application/json"
        connection.request(method, prefix + endpoint, body, request_headers)
        reply = connection.getresponse()
        if reply.status != expected_status:
            raise AssertionError(f"{method} {endpoint} returned {reply.status}: {reply.read()!r}")
        return reply

    try:
        if key:
            unauthorized = request("GET", "/models", 401, authenticated=False)
            assert json.load(unauthorized)["error"]["code"] == "invalid_api_key"
        models = json.load(request("GET", "/models"))
        assert models["object"] == "list" and models["data"]
        model = args.model or models["data"][0]["id"]
        assert json.load(request("GET", f"/models/{quote(model, safe='')}"))["id"] == model

        payload = {
            "model": model,
            "messages": [
                {"role": "developer", "content": "Answer very briefly."},
                {"role": "user", "content": [{"type": "text", "text": "Say hello to Köln."}]},
            ],
            "max_completion_tokens": 12,
            "temperature": 0,
        }
        missing = dict(payload, model="missing-smoke-test-model")
        error = json.load(request("POST", "/chat/completions", 404, missing))
        assert error["error"]["code"] == "model_not_found"
        result = json.load(request("POST", "/chat/completions", payload=payload))
        assert result["object"] == "chat.completion" and result["model"] == model
        choice = result["choices"][0]
        assert choice["message"]["role"] == "assistant"
        assert choice["finish_reason"] in {"stop", "length"}
        usage = result["usage"]
        assert usage["prompt_tokens"] > 0 and usage["completion_tokens"] <= 12
        assert usage["total_tokens"] == usage["prompt_tokens"] + usage["completion_tokens"]

        payload.update(stream=True, stream_options={"include_usage": True})
        stream = request("POST", "/chat/completions", payload=payload)
        assert stream.getheader("Content-Type").startswith("text/event-stream")
        events = [line[6:].strip() for line in stream if line.startswith(b"data: ")]
        assert events[-1] == b"[DONE]"
        chunks = [json.loads(event) for event in events[:-1]]
        assert all(chunk["object"] == "chat.completion.chunk" and chunk["model"] == model for chunk in chunks)
        assert len({chunk["id"] for chunk in chunks}) == 1
        assert chunks[0]["choices"][0]["delta"]["role"] == "assistant"
        assert chunks[-2]["choices"][0]["finish_reason"] == choice["finish_reason"]
        assert chunks[-1]["choices"] == [] and chunks[-1]["usage"] == usage
        text = "".join(chunk["choices"][0]["delta"].get("content", "") for chunk in chunks[:-1])
        assert text == choice["message"]["content"]
    finally:
        connection.close()
    print(f"MiniLLM server smoke passed for {model}")


if __name__ == "__main__":
    main()
