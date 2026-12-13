"""Another provider or your own computer: the `customOpenAI` answer source (issues #105 and #116).

Anything that speaks OpenAI's chat format (Ollama, LM Studio, llama.cpp, Requesty, a company
gateway): the address as typed becomes the chat completions address, the key is sent only when
there is one, a model that refuses tools is asked again without them, and with no model named
the address is asked which it has.
"""

import io
import json
import urllib.error

import pytest

from openclicky_linux import answers, applog
from openclicky_linux.ask import Conversation, Screenshot, request_for
from openclicky_linux.config import LinuxSettings, load_settings, save_settings

OLLAMA = LinuxSettings(custom_openai_url="http://localhost:11434/v1", answer_models={"customOpenAI": "llama3.2-vision"})
CUSTOM = answers.SOURCES_BY_ID.get("customOpenAI")
TOOL = {"name": "open_app", "description": "Opens an app.", "input_schema": {"type": "object", "properties": {"name": {"type": "string"}}}}


def question(tools: list[dict] | None = None) -> answers.AnswerRequest:
    return answers.AnswerRequest(images=[answers.Image(b"\x89PNG", "screen 1")], system_prompt="be brief.", history=[],
                                 user_prompt="what is this?", tools=tools or [])


class _Streamed:
    """What `urlopen` gives back: the lines of a streamed answer."""

    def __init__(self, *pieces: str) -> None:
        self.lines = [f"data: {json.dumps({'choices': [{'delta': {'content': piece}}]})}\n".encode() for piece in pieces] + [b"data: [DONE]\n"]

    def __enter__(self):
        return self

    def __exit__(self, *_exception) -> None:
        pass

    def __iter__(self):
        return iter(self.lines)


class _Listed:
    """What `urlopen` gives back for the models list."""

    def __init__(self, body) -> None:
        self.body = body if isinstance(body, bytes) else json.dumps(body).encode()

    def __enter__(self):
        return self

    def __exit__(self, *_exception) -> None:
        pass

    def read(self) -> bytes:
        return self.body


def refusal(status: int, message: str) -> urllib.error.HTTPError:
    return urllib.error.HTTPError("http://localhost:11434/v1/chat/completions", status, "refused", {},
                                  io.BytesIO(json.dumps({"error": {"message": message}}).encode()))


# MARK: the address


@pytest.mark.parametrize("typed, expected", [
    ("http://localhost:11434", "http://localhost:11434/v1/chat/completions"),
    ("http://localhost:11434/v1/", "http://localhost:11434/v1/chat/completions"),
    ("localhost:1234/v1", "http://localhost:1234/v1/chat/completions"),
    ("192.168.1.20:8080", "http://192.168.1.20:8080/v1/chat/completions"),
    ("https://router.requesty.ai/v1", "https://router.requesty.ai/v1/chat/completions"),
    ("router.requesty.ai/v1", "https://router.requesty.ai/v1/chat/completions"),
    ("https://api.example.com/v1/chat/completions", "https://api.example.com/v1/chat/completions"),
    ("   ", None),
    ("", None),
    (None, None),
])
def test_the_address_as_typed_becomes_the_chat_completions_address(typed, expected):
    assert answers.custom_chat_completions_url(typed) == expected


def test_plain_http_to_a_computer_out_on_the_internet_is_refused_in_plain_words():
    with pytest.raises(answers.CustomEndpointError) as refused:
        answers.custom_chat_completions_url("http://api.example.com/v1")
    assert str(refused.value) == "http only works for a computer on your network. use https."


def test_the_other_errors_are_worded_as_the_mac_words_them():
    with pytest.raises(answers.CustomEndpointError) as not_http:
        answers.custom_chat_completions_url("ftp://x")
    assert str(not_http.value) == "the address has to start with http:// or https://"
    with pytest.raises(answers.CustomEndpointError) as no_host:
        answers.custom_chat_completions_url("http://")
    assert str(no_host.value) == "that doesn’t look like an address. try http://localhost:11434/v1"


@pytest.mark.parametrize("typed", ["ftp://x", "file:///etc/passwd", "http://", "https://:8080/v1", "localhost:port/v1", "http://[::1/v1"])
def test_an_address_that_is_not_http_or_https_to_a_host_is_an_error(typed):
    with pytest.raises(answers.CustomEndpointError):
        answers.custom_chat_completions_url(typed)


@pytest.mark.parametrize("host", ["localhost", "LOCALHOST", "studio.local", "gateway", "127.0.0.1", "127.8.9.10", "10.0.0.5", "172.16.0.1",
                                  "172.31.255.254", "192.168.1.20", "169.254.10.10", "100.64.0.1", "100.127.255.254", "[::1]",
                                  "[fe80::1]", "[febf::1]", "[fc00::1]", "[fd12:3456::1]"])
def test_http_is_allowed_for_a_computer_on_your_network(host):
    assert answers.custom_chat_completions_url(f"http://{host}:8080") == f"http://{host}:8080/v1/chat/completions"
    # Typed without a scheme, a local host gets http.
    assert answers.custom_chat_completions_url(f"{host}:8080") == f"http://{host}:8080/v1/chat/completions"


@pytest.mark.parametrize("host", ["api.example.com", "8.8.8.8", "172.32.0.1", "172.15.0.1", "100.128.0.1", "100.63.0.1", "192.169.0.1",
                                  "169.253.0.1", "[2001:db8::1]", "[fec0::1]", "localhost.example.com", "notlocal.localx"])
def test_http_is_refused_for_every_other_host_and_no_scheme_means_https(host):
    with pytest.raises(answers.CustomEndpointError, match="http only works for a computer on your network"):
        answers.custom_chat_completions_url(f"http://{host}/v1")
    assert answers.custom_chat_completions_url(f"{host}/v1") == f"https://{host}/v1/chat/completions"


def test_the_path_and_the_query_are_kept():
    assert answers.custom_chat_completions_url("https://gateway.example.com/openai/deployments/gpt/?api-version=2024-10-21") == \
        "https://gateway.example.com/openai/deployments/gpt/chat/completions?api-version=2024-10-21"
    assert answers.custom_chat_completions_url("http://localhost:8080/chat/completions///") == "http://localhost:8080/chat/completions"
    assert answers.custom_chat_completions_url("HTTP://localhost:8080//") == "http://localhost:8080/v1/chat/completions"


def test_the_models_list_is_beside_the_chat_completions_address():
    assert answers.custom_models_url("http://localhost:11434") == "http://localhost:11434/v1/models"
    assert answers.custom_models_url("router.requesty.ai/v1") == "https://router.requesty.ai/v1/models"
    assert answers.custom_models_url("https://api.example.com/v1/chat/completions?key=1") == "https://api.example.com/v1/models?key=1"
    assert answers.custom_models_url("  ") is None
    with pytest.raises(answers.CustomEndpointError):
        answers.custom_models_url("ftp://x")


# MARK: who answers


def test_custom_is_named_as_the_windows_client_has_named_it_since_0_11():
    assert (CUSTOM.id, CUSTOM.display_name, CUSTOM.short_name, CUSTOM.default_model) == ("customOpenAI", "Your OpenAI-compatible server", "your server", None)


def test_custom_can_answer_with_a_usable_address_alone():
    assert answers.can_answer(CUSTOM, OLLAMA)
    assert answers.can_answer(CUSTOM, LinuxSettings(custom_openai_url="http://localhost:11434/v1"))
    assert answers.can_answer(CUSTOM, LinuxSettings(custom_openai_url="localhost:1234", answer_models={"customOpenAI": "  "}))
    assert not answers.can_answer(CUSTOM, LinuxSettings())
    assert not answers.can_answer(CUSTOM, LinuxSettings(custom_openai_url="   ", answer_models={"customOpenAI": "llama3.2-vision"}))
    assert not answers.can_answer(CUSTOM, LinuxSettings(custom_openai_key="sk", answer_models={"customOpenAI": "llama3.2-vision"}))
    # An address that cannot be used cannot answer.
    assert not answers.can_answer(CUSTOM, LinuxSettings(custom_openai_url="http://api.example.com/v1", answer_models={"customOpenAI": "m"}))
    assert not answers.can_answer(CUSTOM, LinuxSettings(custom_openai_url="ftp://x"))
    assert answers.model_for(CUSTOM, OLLAMA) == "llama3.2-vision"
    assert answers.model_for(CUSTOM, LinuxSettings(custom_openai_url="http://localhost:11434/v1")) is None


def test_automatic_tries_custom_after_every_own_key_and_before_the_plans_and_the_account(monkeypatch):
    monkeypatch.setattr(answers, "plan_cli", lambda name: f"/usr/bin/{name}")
    everything = LinuxSettings(anthropic_api_key="a", openrouter_api_key="b", openai_api_key="c", gemini_api_key="d", xai_api_key="e",
                               mistral_api_key="f", groq_api_key="g", custom_openai_url="http://localhost:11434",
                               answer_models={"customOpenAI": "llama3.2-vision"}, use_claude_code_plan=True, use_codex_plan=True, account_token="tok")
    assert [source.id for source in answers.sources_in_order(everything)] == [
        "anthropic", "openRouter", "openAI", "gemini", "xai", "mistral", "groq", "customOpenAI", "claudeCodePlan", "codexPlan", "openClickyAccount"]
    with_an_account = LinuxSettings(custom_openai_url="http://localhost:11434", answer_models={"customOpenAI": "m"}, account_token="tok")
    assert answers.answering_source(with_an_account).id == "customOpenAI"
    # Picked, it answers even when a key comes first; picked with an address that cannot be used, Automatic takes over.
    assert answers.answering_source(LinuxSettings(openai_api_key="c", answer_source="customOpenAI", custom_openai_url="localhost:1234")).id == "customOpenAI"
    assert answers.answering_source(LinuxSettings(openai_api_key="c", answer_source="customOpenAI", custom_openai_url="ftp://x")).id == "openAI"


# MARK: the request


def test_the_request_is_the_plain_chat_completions_one_with_no_key_when_there_is_none():
    request = answers.http_request(CUSTOM, question([TOOL]), OLLAMA)
    assert request.full_url == "http://localhost:11434/v1/chat/completions" and request.get_method() == "POST"
    assert request.get_header("Authorization") is None
    assert {name.lower() for name, _value in request.header_items()} == {"content-type"}
    body = json.loads(request.data)
    assert set(body) == {"model", "max_tokens", "messages", "stream", "tools"}
    assert (body["model"], body["max_tokens"], body["stream"]) == ("llama3.2-vision", 400, True)
    assert body["messages"][0] == {"role": "system", "content": "be brief."}
    assert body["messages"][-1]["content"][0]["type"] == "image_url"
    assert body["tools"][0]["function"]["name"] == "open_app"


def test_a_key_is_sent_as_a_bearer_token_only_when_there_is_one():
    with_a_key = LinuxSettings(custom_openai_url="router.requesty.ai/v1", custom_openai_key="sk-req", answer_models={"customOpenAI": "openai/gpt-4o"})
    request = answers.http_request(CUSTOM, question(), with_a_key)
    assert request.full_url == "https://router.requesty.ai/v1/chat/completions"
    assert request.get_header("Authorization") == "Bearer sk-req"
    assert request.get_header("Http-referer") is None and request.get_header("X-title") is None


def test_a_typed_question_goes_to_the_address(monkeypatch):
    routed = request_for("hi", Screenshot(png_bytes=b"\x89PNG", width=1280, height=800, scale=1.0), Conversation(), OLLAMA)
    assert routed.kind == "customopenai" and routed.request.full_url == "http://localhost:11434/v1/chat/completions"


def test_a_bad_address_is_said_in_plain_words_instead_of_asked(monkeypatch):
    monkeypatch.setattr(answers.urllib.request, "urlopen", lambda request, timeout=0: pytest.fail("nothing may be sent"))
    plain_http = LinuxSettings(custom_openai_url="http://api.example.com/v1", custom_openai_key="sk", answer_models={"customOpenAI": "m"})
    with pytest.raises(answers.AnswerError, match="http only works for a computer on your network. use https."):
        answers.answer(CUSTOM, question(), plain_http)
    assert answers.check(CUSTOM, plain_http) == "Http only works for a computer on your network. use https."
    assert answers.check(CUSTOM, LinuxSettings(custom_openai_url="ftp://x")) == "The address has to start with http:// or https://"


# MARK: the answer


def test_the_answer_streams_back_as_it_does_from_the_other_compatible_sources(monkeypatch):
    asked = []
    monkeypatch.setattr(answers.urllib.request, "urlopen", lambda request, timeout=0: asked.append(request) or _Streamed("it's a ", "terminal."))
    heard = []
    text, calls = answers.answer(CUSTOM, question(), OLLAMA, heard.append)
    assert (text, calls, heard) == ("it's a terminal.", [], ["it's a ", "terminal."])
    assert len(asked) == 1


@pytest.mark.parametrize("status", [400, 422])
def test_a_model_that_refuses_tools_is_asked_once_more_without_them(monkeypatch, tmp_path, status):
    monkeypatch.setattr(applog, "_path", tmp_path / "log.txt")
    asked = []

    def fake_urlopen(request, timeout=0):
        asked.append(json.loads(request.data))
        if "tools" in asked[-1]:
            raise refusal(status, "registry.ollama.ai/library/llava:latest does not support TOOLS")
        return _Streamed("a red square.")

    monkeypatch.setattr(answers.urllib.request, "urlopen", fake_urlopen)
    text, calls = answers.answer(CUSTOM, question([TOOL]), OLLAMA)
    assert (text, calls) == ("a red square.", [])
    assert ["tools" in body for body in asked] == [True, False]
    # But for the tools, the second request is the first.
    assert {key: value for key, value in asked[0].items() if key != "tools"} == asked[1]
    logged = (tmp_path / "log.txt").read_text().splitlines()
    assert len(logged) == 1 and "customOpenAI" in logged[0] and "without tools" in logged[0]


def test_tools_are_dropped_only_once_and_only_for_a_refusal_about_tools(monkeypatch):
    asked = []

    def always_refuses(message: str, status: int = 400):
        def fake_urlopen(request, timeout=0):
            asked.append(json.loads(request.data))
            raise refusal(status, message)
        return fake_urlopen

    monkeypatch.setattr(answers.urllib.request, "urlopen", always_refuses("this model does not support tools"))
    with pytest.raises(answers.AnswerError, match=r"your server couldn't answer \(400: this model does not support tools\)"):
        answers.answer(CUSTOM, question([TOOL]), OLLAMA)
    assert ["tools" in body for body in asked] == [True, False]

    for message, status, tools in (("model not found", 400, [TOOL]),               # not about tools
                                   ("tools are not available", 500, [TOOL]),      # not a 400 or a 422
                                   ("tools are not available", 400, [])):         # none were sent
        asked.clear()
        monkeypatch.setattr(answers.urllib.request, "urlopen", always_refuses(message, status))
        with pytest.raises(answers.AnswerError):
            answers.answer(CUSTOM, question(tools), OLLAMA)
        assert len(asked) == 1, message


def test_the_other_sources_never_ask_again_without_tools(monkeypatch):
    asked = []

    def fake_urlopen(request, timeout=0):
        asked.append(request)
        raise refusal(400, "tools are not supported")

    monkeypatch.setattr(answers.urllib.request, "urlopen", fake_urlopen)
    with pytest.raises(answers.AnswerError, match="groq couldn't answer"):
        answers.answer(answers.SOURCES_BY_ID["groq"], question([TOOL]), LinuxSettings(groq_api_key="gsk"))
    assert len(asked) == 1


def test_nothing_answering_at_the_address_says_to_check_the_app_is_running(monkeypatch):
    def nobody_home(request, timeout=0):
        raise urllib.error.URLError(ConnectionRefusedError(61, "Connection refused"))

    monkeypatch.setattr(answers.urllib.request, "urlopen", nobody_home)
    with pytest.raises(answers.AnswerError) as failure:
        answers.answer(CUSTOM, question(), OLLAMA)
    assert str(failure.value) == "nothing answered at localhost:11434. check that the app (for example ollama) is running."
    assert answers.check(CUSTOM, OLLAMA) == "Nothing answered at localhost:11434. check that the app (for example ollama) is running."
    # Another source that cannot be reached keeps its own sentence.
    with pytest.raises(answers.AnswerError, match="^couldn't reach groq.$"):
        answers.answer(answers.SOURCES_BY_ID["groq"], question(), LinuxSettings(groq_api_key="gsk"))


def test_an_address_that_cannot_be_reached_for_another_reason_says_so(monkeypatch):
    def timed_out(request, timeout=0):
        raise TimeoutError("timed out")

    monkeypatch.setattr(answers.urllib.request, "urlopen", timed_out)
    with pytest.raises(answers.AnswerError, match=r"^couldn't reach router.requesty.ai.$"):
        answers.answer(CUSTOM, question(), LinuxSettings(custom_openai_url="router.requesty.ai/v1", answer_models={"customOpenAI": "m"}))


def test_the_test_button_asks_about_the_red_square_and_says_what_is_missing(monkeypatch):
    asked = []
    monkeypatch.setattr(answers.urllib.request, "urlopen", lambda request, timeout=0: asked.append(json.loads(request.data)) or _Streamed("red"))
    assert answers.check(CUSTOM, OLLAMA).startswith("✓ Works.")
    assert asked[0]["model"] == "llama3.2-vision" and asked[0]["messages"][-1]["content"][0]["type"] == "image_url"
    assert answers.check(CUSTOM, LinuxSettings()) == "Add the address first."
    assert len(asked) == 1


# MARK: no model named


def test_a_name_that_says_it_sees_images_is_told_from_one_that_does_not():
    for name in ("llava", "LLaVA:13b", "llama3.2-vision", "qwen2-vl", "Qwen2-VL-7B", "vl-large", "gemma3:4b", "gemma-3-27b-it", "minicpm-v",
                 "pixtral-12b", "moondream", "bakllava", "qwen2.5vl:7b", "granite3.2-vision", "mistral-small3.1"):
        assert answers.is_vision_model_name(name), name
    for name in ("qwen3", "phi4", "llama3.2", "gemma2", "mistral-small", "deepseek-r1", ""):
        assert not answers.is_vision_model_name(name), name


def test_the_first_model_that_sees_images_is_chosen_else_the_first():
    assert answers.choose_custom_model(["qwen3", "llama3.2-vision", "llava"]) == "llama3.2-vision"
    assert answers.choose_custom_model(["qwen3", "phi4"]) == "qwen3"
    assert answers.choose_custom_model([]) is None


def test_the_models_list_is_read_in_openais_shape_and_anything_else_is_empty():
    assert answers.custom_model_ids(json.dumps({"object": "list", "data": [{"id": "qwen3"}, {"id": "llava", "object": "model"}]}).encode()) == ["qwen3", "llava"]
    assert answers.custom_model_ids(json.dumps({"data": [{"id": 3}, "llava", {"name": "x"}, {"id": " "}, {"id": "phi4"}]}).encode()) == ["phi4"]
    for body in (b"", b"not json", b"[]", b'{"models": [{"name": "llava"}]}', b'{"data": "llava"}', b'{"data": []}', b"null"):
        assert answers.custom_model_ids(body) == [], body


def test_with_no_model_named_the_address_is_asked_which_it_has_and_one_that_sees_images_is_asked(monkeypatch):
    asked = []

    def fake_urlopen(request, timeout=0):
        asked.append((request.get_method(), request.full_url, request.get_header("Authorization"), timeout,
                      json.loads(request.data)["model"] if request.data else None))
        return _Listed({"data": [{"id": "qwen3"}, {"id": "llama3.2-vision"}]}) if request.get_method() == "GET" else _Streamed("red")

    monkeypatch.setattr(answers.urllib.request, "urlopen", fake_urlopen)
    address_alone = LinuxSettings(custom_openai_url="localhost:11434")
    assert answers.answer(CUSTOM, question(), address_alone) == ("red", [])
    assert asked == [("GET", "http://localhost:11434/v1/models", None, 5, None),
                     ("POST", "http://localhost:11434/v1/chat/completions", None, answers.REQUEST_TIMEOUT_SECONDS, "llama3.2-vision")]
    asked.clear()
    with_a_key = LinuxSettings(custom_openai_url="router.requesty.ai/v1", custom_openai_key="sk-req")
    assert answers.check(CUSTOM, with_a_key).startswith("✓ Works.")
    assert [(method, url, key) for method, url, key, _timeout, _model in asked] == [
        ("GET", "https://router.requesty.ai/v1/models", "Bearer sk-req"),
        ("POST", "https://router.requesty.ai/v1/chat/completions", "Bearer sk-req")]
    # A model that is named is asked, and the list is not.
    asked.clear()
    answers.answer(CUSTOM, question(), OLLAMA)
    assert [(method, model) for method, _url, _key, _timeout, model in asked] == [("POST", "llama3.2-vision")]


def test_the_model_from_the_list_is_the_one_asked_again_without_tools(monkeypatch):
    posted = []

    def fake_urlopen(request, timeout=0):
        if request.get_method() == "GET":
            return _Listed({"data": [{"id": "phi4"}]})
        posted.append(json.loads(request.data))
        if "tools" in posted[-1]:
            raise refusal(400, "phi4 does not support tools")
        return _Streamed("ok")

    monkeypatch.setattr(answers.urllib.request, "urlopen", fake_urlopen)
    assert answers.answer(CUSTOM, question([TOOL]), LinuxSettings(custom_openai_url="localhost:11434")) == ("ok", [])
    assert [(body["model"], "tools" in body) for body in posted] == [("phi4", True), ("phi4", False)]


@pytest.mark.parametrize("outcome", [_Listed({"data": []}), _Listed(b"<html>not a list</html>"), _Listed({"models": [{"name": "llava"}]}),
                                     refusal(404, "no such page"), refusal(401, "no key"), TimeoutError("timed out"),
                                     urllib.error.URLError(OSError("name not known"))])
def test_a_list_that_is_empty_or_cannot_be_read_asks_for_a_model_to_be_named(monkeypatch, outcome):
    asked = []

    def fake_urlopen(request, timeout=0):
        asked.append(request.get_method())
        if isinstance(outcome, BaseException):
            raise outcome
        return outcome

    monkeypatch.setattr(answers.urllib.request, "urlopen", fake_urlopen)
    with pytest.raises(answers.AnswerError) as failure:
        answers.answer(CUSTOM, question(), LinuxSettings(custom_openai_url="localhost:11434"))
    assert str(failure.value) == "couldn't read which models it has. name one in settings, keys and plans, and check that the app serving it is running."
    assert asked == ["GET"]


def test_nothing_answering_when_the_list_is_asked_for_says_so_too(monkeypatch):
    def nobody_home(request, timeout=0):
        raise urllib.error.URLError(ConnectionRefusedError(61, "Connection refused"))

    monkeypatch.setattr(answers.urllib.request, "urlopen", nobody_home)
    assert answers.check(CUSTOM, LinuxSettings(custom_openai_url="localhost:11434")) == \
        "Nothing answered at localhost:11434. check that the app (for example ollama) is running."


def test_building_the_request_never_asks_for_the_list(monkeypatch):
    # `--check` and `ask.request_for` build a request without sending it: nothing may be fetched for that.
    monkeypatch.setattr(answers.urllib.request, "urlopen", lambda request, timeout=0: pytest.fail("nothing may be sent"))
    request = answers.http_request(CUSTOM, question(), LinuxSettings(custom_openai_url="localhost:11434"))
    assert request.full_url == "http://localhost:11434/v1/chat/completions"
    assert json.loads(answers.http_request(CUSTOM, question(), LinuxSettings(custom_openai_url="localhost:11434"), model="llava").data)["model"] == "llava"


# MARK: shell.json


def test_the_address_the_key_and_the_model_are_read_from_shell_json(tmp_path):
    shell_json = tmp_path / "shell.json"
    shell_json.write_text(json.dumps({"customOpenAIUrl": " http://localhost:11434/v1 ", "customOpenAIKey": " sk-local ",
                                      "answerModels": {"customOpenAI": "llama3.2-vision", "openAI": "gpt-4.1-mini"}}))
    settings = load_settings(shell_json, environment={})
    assert (settings.custom_openai_url, settings.custom_openai_key, settings.custom_openai_model) == ("http://localhost:11434/v1", "sk-local", "llama3.2-vision")
    assert answers.answering_source(settings).id == "customOpenAI"
    nothing = load_settings(tmp_path / "absent.json", environment={})
    assert (nothing.custom_openai_url, nothing.custom_openai_key, nothing.custom_openai_model) == (None, None, None)


def test_saving_writes_the_model_into_answer_models_and_keeps_the_other_sources_models(tmp_path):
    shell_json = tmp_path / "shell.json"
    shell_json.write_text(json.dumps({"answerModels": {"openAI": "gpt-4.1-mini"}, "token": "tok"}))
    save_settings({"custom_openai_url": " localhost:11434 ", "custom_openai_key": "", "custom_openai_model": " llama3.2-vision "}, shell_json)
    assert json.loads(shell_json.read_text()) == {"answerModels": {"openAI": "gpt-4.1-mini", "customOpenAI": "llama3.2-vision"}, "token": "tok",
                                                  "customOpenAIUrl": "localhost:11434"}
    save_settings({"custom_openai_key": "sk-local", "custom_openai_model": ""}, shell_json)
    assert json.loads(shell_json.read_text()) == {"answerModels": {"openAI": "gpt-4.1-mini"}, "token": "tok",
                                                  "customOpenAIUrl": "localhost:11434", "customOpenAIKey": "sk-local"}


def test_an_emptied_model_leaves_no_empty_answer_models_behind(tmp_path):
    shell_json = tmp_path / "shell.json"
    save_settings({"custom_openai_model": "llava"}, shell_json)
    assert json.loads(shell_json.read_text()) == {"answerModels": {"customOpenAI": "llava"}}
    save_settings({"custom_openai_model": None, "custom_openai_url": None}, shell_json)
    assert json.loads(shell_json.read_text()) == {}
    # An `answerModels` that is not a map (written by hand) is replaced, never crashed on.
    shell_json.write_text(json.dumps({"answerModels": "llava"}))
    save_settings({"custom_openai_model": "llava"}, shell_json)
    assert json.loads(shell_json.read_text()) == {"answerModels": {"customOpenAI": "llava"}}
