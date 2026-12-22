"""Unit tests for CodeExecutionService, provider routing, E2B batching/cleanup, and security guards."""

import json
import pytest
import httpx

from app.config.settings import Settings
from app.services.code_execution import (
    CodeExecutionService,
    E2BProvider,
    ExecutionRequest,
    Judge0Provider,
    MockCodeProvider,
    OnlineCompilerProvider,
    TestCaseSpec,
    normalize_output,
    truncate_output,
    validate_compiler_flags,
)


def test_validate_compiler_flags_allowlist_and_injection_rejection():
    assert validate_compiler_flags("-O2 -std=c++17 -lpthread -lm") == [
        "-O2", "-std=c++17", "-lpthread", "-lm"
    ]
    assert validate_compiler_flags("") == []

    with pytest.raises(ValueError, match="Unsupported"):
        validate_compiler_flags("-O2; rm -rf /")

    with pytest.raises(ValueError, match="Unsupported"):
        validate_compiler_flags("-Wl,--script=/etc/passwd")


def test_output_normalization_and_truncation():
    assert normalize_output("hello  \r\nworld\t \r\n\n") == "hello\nworld"
    assert normalize_output("") == ""

    long_str = "a" * 500
    truncated, was_trunc = truncate_output(long_str, 100)
    assert was_trunc is True
    assert truncated.endswith("[Output truncated]")
    assert len(truncated) < 150


def test_production_settings_reject_mock_provider():
    with pytest.raises(ValueError, match="mock"):
        Settings(
            ENVIRONMENT="production",
            DEBUG=False,
            JWT_SECRET_KEY="x" * 40,
            DATABASE_URL="postgresql+asyncpg://prod:strongpass@db:5432/prod_db",
            ALLOWED_ORIGINS="https://app.professoros.edu.pk",
            CODE_EXECUTION_PROVIDER="mock",
        )


def test_profile_routing_onlinecompiler_and_e2b():
    s = Settings(
        CODE_EXECUTION_PROVIDER="auto",
        ONLINECOMPILER_API_KEY="oc_test_key",
        E2B_API_KEY="e2b_test_key",
    )
    svc = CodeExecutionService(settings=s)

    p_std, w1 = svc.resolve_provider("standard")
    assert isinstance(p_std, OnlineCompilerProvider)
    assert w1 is None

    p_ds, w2 = svc.resolve_provider("data_science")
    assert isinstance(p_ds, OnlineCompilerProvider)
    assert w2 is None

    p_os, w3 = svc.resolve_provider("systems_os")
    assert isinstance(p_os, E2BProvider)
    assert w3 is None

    # Graceful fallback with warning if E2B_API_KEY missing for systems_os
    s_no_e2b = Settings(
        CODE_EXECUTION_PROVIDER="auto",
        ONLINECOMPILER_API_KEY="oc_test_key",
        E2B_API_KEY="",
    )
    p_fb, w_fb = CodeExecutionService(settings=s_no_e2b).resolve_provider("systems_os")
    assert isinstance(p_fb, OnlineCompilerProvider)
    assert w_fb is not None and "E2B_API_KEY" in w_fb


@pytest.mark.asyncio
async def test_onlinecompiler_bare_auth_header_and_429_retry():
    seen_headers = []
    attempts = 0

    def handler(request: httpx.Request) -> httpx.Response:
        nonlocal attempts
        attempts += 1
        seen_headers.append(dict(request.headers))
        if attempts == 1:
            return httpx.Response(429, json={"error": "rate limited"})
        return httpx.Response(
            200,
            json={"output": "42\n", "error": "", "exit_code": 0, "time_ms": 25, "memory_kb": 4096},
        )

    transport = httpx.MockTransport(handler)
    provider = OnlineCompilerProvider(
        base_url="https://api.onlinecompiler.io",
        api_key="my_bare_key_123",
        transport=transport,
    )
    res = await provider.execute(
        ExecutionRequest(language="python", source_code="print(42)")
    )
    assert attempts == 2
    assert seen_headers[0]["authorization"] == "my_bare_key_123"
    assert not seen_headers[0]["authorization"].startswith("Bearer ")
    assert res.status == "accepted"
    assert res.stdout == "42\n"
    assert res.time_ms == 25


@pytest.mark.asyncio
async def test_e2b_single_vm_batching_and_guaranteed_kill_on_error():
    import base64
    import struct

    def connect_resp(stdout_str: str = "", exit_code: int = 0) -> bytes:
        frames = []
        if stdout_str:
            b64 = base64.b64encode(stdout_str.encode()).decode()
            frames.append({"event": {"data": {"stdout": b64}}})
        frames.append({"event": {"end": {"exited": True, "exitCode": exit_code}}})
        out = bytearray()
        for f in frames:
            b = json.dumps(f).encode("utf-8")
            out.extend(struct.pack(">BI", 0, len(b)) + b)
        return bytes(out)

    calls = []

    def handler(request: httpx.Request) -> httpx.Response:
        calls.append((request.method, str(request.url)))
        if request.method == "POST" and request.url.path == "/sandboxes":
            return httpx.Response(
                201,
                json={"sandboxID": "sbx_abc123", "envdAccessToken": "tok_123", "domain": "e2b.app"},
            )
        if request.method == "POST" and request.url.path == "/process.Process/Start":
            raw_body = request.content[5:].decode("utf-8")
            body = json.loads(raw_body)
            cmd_str = " ".join(body["process"]["args"])
            if "gcc" in cmd_str or "mkdir" in cmd_str:
                return httpx.Response(200, content=connect_resp("", 0))
            return httpx.Response(200, content=connect_resp("pid=1\n", 0))
        if request.method == "DELETE" and request.url.path == "/sandboxes/sbx_abc123":
            return httpx.Response(204)
        return httpx.Response(404)

    provider = E2BProvider(
        api_url="https://api.e2b.dev",
        api_key="e2b_key",
        transport=httpx.MockTransport(handler),
    )
    req = ExecutionRequest(
        language="c",
        source_code="#include <stdio.h>\nint main(){printf(\"pid=1\\n\");return 0;}",
        execution_profile="systems_os",
        compiler_flags="-lpthread",
    )
    cases = [
        TestCaseSpec(id="1", name="T1", stdin="1", expected_output="pid=1"),
        TestCaseSpec(id="2", name="T2", stdin="2", expected_output="pid=1"),
    ]
    results = await provider.execute_batch(req, cases)
    assert len(results) == 2
    assert all(r.status == "accepted" for r in results)
    # Only ONE sandbox created and ALWAYS deleted!
    create_calls = [c for c in calls if c == ("POST", "https://api.e2b.dev/sandboxes")]
    delete_calls = [c for c in calls if c == ("DELETE", "https://api.e2b.dev/sandboxes/sbx_abc123")]
    assert len(create_calls) == 1
    assert len(delete_calls) == 1

    # Also verify DELETE runs even when compile/command raises an exception
    calls.clear()

    def failing_handler(request: httpx.Request) -> httpx.Response:
        calls.append((request.method, str(request.url)))
        if request.method == "POST" and request.url.path == "/sandboxes":
            return httpx.Response(
                201,
                json={"sandboxID": "sbx_fail999", "envdAccessToken": "tok_999", "domain": "e2b.app"},
            )
        if request.method == "POST" and request.url.path == "/process.Process/Start":
            raise httpx.ConnectError("boom")
        if request.method == "DELETE":
            return httpx.Response(204)
        return httpx.Response(500)

    failing_provider = E2BProvider(
        api_url="https://api.e2b.dev",
        api_key="e2b_key",
        transport=httpx.MockTransport(failing_handler),
    )
    fail_res = await failing_provider.execute_batch(req, cases)
    assert all(r.status == "provider_error" for r in fail_res)
    assert ("DELETE", "https://api.e2b.dev/sandboxes/sbx_fail999") in calls


@pytest.mark.asyncio
async def test_judge0_base64_and_compile_error_short_circuit():
    import base64

    def b64(s: str) -> str:
        return base64.b64encode(s.encode()).decode()

    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200,
            json={
                "status": {"id": 3, "description": "Accepted"},
                "stdout": b64("hello world\n"),
                "stderr": "",
                "compile_output": "",
                "time": "0.042",
                "memory": 5120,
            },
        )

    j0 = Judge0Provider("https://judge0.example", api_key="j0key", transport=httpx.MockTransport(handler))
    res = await j0.execute(ExecutionRequest(language="python", source_code="print('hello world')"))
    assert res.status == "accepted"
    assert res.stdout == "hello world\n"
    assert res.time_ms == 42
    assert res.memory_kb == 5120

    # Short-circuit test: compile_error executes only once across 5 test cases
    exec_count = 0

    class CountingCompileFailProvider(MockCodeProvider):
        async def execute(self, request: ExecutionRequest):
            nonlocal exec_count
            exec_count += 1
            return await super().execute(request)

    svc = CodeExecutionService(settings=Settings(CODE_EXECUTION_PROVIDER="mock"))
    svc.resolve_provider = lambda _profile="standard": (CountingCompileFailProvider(), None)  # type: ignore
    suite = await svc.run_test_suite(
        ExecutionRequest(language="python", source_code="SYNTAX_ERROR"),
        [TestCaseSpec(id=str(i), name=f"C{i}", expected_output="ok") for i in range(5)],
    )
    assert exec_count == 1
    assert suite.status == "compile_error"
    assert suite.passed_count == 0


@pytest.mark.asyncio
@pytest.mark.parametrize("failure,expected", [
    (httpx.ReadTimeout(""), "endless loop"),
    (httpx.ConnectError("dns secret-host"), "could not be reached"),
])
async def test_runner_failures_give_students_a_useful_message(failure, expected):
    from app.services.code_execution import ExecutionRequest, OnlineCompilerProvider

    def _fail(request):
        raise failure

    provider = OnlineCompilerProvider(
        api_key="k", base_url="https://runner.test", transport=httpx.MockTransport(_fail)
    )
    result = await provider.execute(ExecutionRequest(language="python", source_code="while True: pass"))
    assert result.status == "provider_error"  # never graded as a failed test
    assert expected in result.stderr and "secret-host" not in result.stderr
