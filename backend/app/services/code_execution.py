"""ProfessorOS – Pluggable Hosted Code Execution Service.

Supports zero-self-hosting sandbox execution across:
  - OnlineCompiler.io (standard & Python data science workloads)
  - E2B Firecracker MicroVMs (OS/systems workloads: fork, pthread, pipes, IPC)
  - Judge0 CE / RapidAPI (optional fallback)
  - MockCodeProvider (deterministic local testing / offline demos; blocked in prod)
"""

from __future__ import annotations

import asyncio
import base64
import logging
import random
import re
import struct
import time
from dataclasses import dataclass
from typing import Any, Dict, List, Optional, Protocol

import httpx
from pydantic import BaseModel, Field

from app.config.settings import get_settings
from app.services.cache_service import get_redis

logger = logging.getLogger("professor_os.code_execution")


@dataclass(frozen=True)
class LanguageSpec:
    id: str
    name: str
    file_name: str
    extension: str
    onlinecompiler_id: str
    judge0_id: int
    default_compiler_flags: str
    default_starter_code: str


SUPPORTED_LANGUAGES: Dict[str, LanguageSpec] = {
    "python": LanguageSpec(
        id="python",
        name="Python 3",
        file_name="main.py",
        extension=".py",
        onlinecompiler_id="python-3.14",
        judge0_id=71,
        default_compiler_flags="",
        default_starter_code=(
            "def solve():\n"
            "    # Read input and write your solution\n"
            "    pass\n\n\n"
            "if __name__ == '__main__':\n"
            "    solve()\n"
        ),
    ),
    "c": LanguageSpec(
        id="c",
        name="C (GCC)",
        file_name="main.c",
        extension=".c",
        onlinecompiler_id="gcc-15",
        judge0_id=50,
        default_compiler_flags="-O2 -lm -lpthread",
        default_starter_code=(
            "#include <stdio.h>\n"
            "#include <stdlib.h>\n\n"
            "int main(void) {\n"
            "    // Write your C solution here\n"
            "    return 0;\n"
            "}\n"
        ),
    ),
    "cpp": LanguageSpec(
        id="cpp",
        name="C++ (G++17)",
        file_name="main.cpp",
        extension=".cpp",
        onlinecompiler_id="g++-15",
        judge0_id=54,
        default_compiler_flags="-O2 -std=c++17 -lm -lpthread",
        default_starter_code=(
            "#include <iostream>\n"
            "using namespace std;\n\n"
            "int main() {\n"
            "    ios::sync_with_stdio(false);\n"
            "    cin.tie(nullptr);\n"
            "    // Write your C++ solution here\n"
            "    return 0;\n"
            "}\n"
        ),
    ),
    "java": LanguageSpec(
        id="java",
        name="Java (OpenJDK 25)",
        file_name="Main.java",
        extension=".java",
        onlinecompiler_id="openjdk-25",
        judge0_id=62,
        default_compiler_flags="",
        default_starter_code=(
            "import java.util.*;\n\n"
            "public class Main {\n"
            "    public static void main(String[] args) {\n"
            "        // Write your Java solution here\n"
            "    }\n"
            "}\n"
        ),
    ),
}

EXECUTION_PROFILES: Dict[str, Dict[str, str]] = {
    "standard": {
        "id": "standard",
        "label": "Standard (PF / OOP / DSA)",
        "description": "Fast compilation & execution for Python 3, C, C++, and Java.",
    },
    "data_science": {
        "id": "data_science",
        "label": "Python Data Science",
        "description": "Python environment with NumPy, Pandas, and scikit-learn support.",
    },
    "systems_os": {
        "id": "systems_os",
        "label": "Systems / OS Kernel Sandbox",
        "description": "Isolated Linux MicroVM supporting fork(), pthread, pipes, and POSIX IPC.",
    },
}

ALLOWED_COMPILER_FLAGS = frozenset({
    "-O0", "-O1", "-O2", "-Wall", "-Wextra",
    "-lm", "-lpthread", "-pthread",
    "-std=c99", "-std=c11", "-std=c++14", "-std=c++17", "-std=c++20",
})


def validate_compiler_flags(raw: Optional[str]) -> List[str]:
    """Allow only safe, predefined compiler flags; reject arbitrary flags/shell tokens."""
    if not raw or not raw.strip():
        return []
    tokens = raw.strip().split()
    invalid = [t for t in tokens if t not in ALLOWED_COMPILER_FLAGS]
    if invalid:
        raise ValueError(f"Unsupported or disallowed compiler flags: {', '.join(invalid)}")
    return tokens


def normalize_output(text: Optional[str]) -> str:
    """Normalize CRLF, trailing spaces per line, and trailing newlines for fair test comparison."""
    if not text:
        return ""
    lines = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    cleaned = [line.rstrip() for line in lines]
    while cleaned and cleaned[-1] == "":
        cleaned.pop()
    return "\n".join(cleaned)


def truncate_output(text: Optional[str], max_bytes: int) -> tuple[str, bool]:
    """Truncate output strings cleanly to max_bytes UTF-8."""
    if not text:
        return "", False
    encoded = text.encode("utf-8", errors="replace")
    if len(encoded) <= max_bytes:
        return text, False
    sliced = encoded[:max_bytes].decode("utf-8", errors="ignore")
    return f"{sliced}\n... [Output truncated]", True


class ExecutionRequest(BaseModel):
    language: str
    source_code: str
    stdin: str = ""
    execution_profile: str = "standard"
    time_limit_sec: float = Field(default=5.0, gt=0.1, le=30.0)
    memory_limit_mb: int = Field(default=256, ge=32, le=2048)
    compiler_flags: str = ""


def _unreachable_message(exc: Exception) -> str:
    """What the student reads when the code runner gave no result.

    The status stays "provider_error": a timeout may be the runner's fault, and graders
    must not count it as a failed test.
    """
    if isinstance(exc, httpx.TimeoutException):
        return (
            "Your program did not finish in time. Check it for an endless loop or for input "
            "it is still waiting for, then run it again."
        )
    return "The code runner could not be reached. Your code is safe; please try again in a moment."


class ExecutionResult(BaseModel):
    status: str  # accepted | compile_error | runtime_error | tle | mle | provider_error
    stdout: str = ""
    stderr: str = ""
    compile_output: str = ""
    exit_code: Optional[int] = None
    time_ms: Optional[int] = None
    memory_kb: Optional[int] = None
    provider: str = "unknown"
    truncated: bool = False
    warning: Optional[str] = None


class TestCaseSpec(BaseModel):
    __test__ = False
    id: str = ""
    name: str = "Test Case"
    stdin: str = ""
    expected_output: str = ""
    weight: float = Field(default=1.0, gt=0)
    is_hidden: bool = False
    exact_match: bool = False


class TestCaseOutcome(BaseModel):
    __test__ = False
    id: str = ""
    name: str
    is_hidden: bool = False
    weight: float = 1.0
    passed: bool = False
    status: str = "wrong_answer"
    stdin: str = ""
    expected_output: str = ""
    actual_output: str = ""
    stderr: str = ""
    time_ms: Optional[int] = None
    memory_kb: Optional[int] = None


class TestSuiteResult(BaseModel):
    __test__ = False
    status: str  # accepted | wrong_answer | compile_error | runtime_error | tle | provider_error
    provider: str
    passed_count: int = 0
    total_count: int = 0
    weighted_score_pct: float = 0.0
    compile_error: str = ""
    total_time_ms: int = 0
    max_memory_kb: Optional[int] = None
    warning: Optional[str] = None
    outcomes: List[TestCaseOutcome] = Field(default_factory=list)


class CodeExecutionProvider(Protocol):
    name: str

    async def execute(self, request: ExecutionRequest) -> ExecutionResult:
        ...


def _finalize_result(
    res: ExecutionResult,
    max_output_bytes: int,
    warning: Optional[str] = None,
) -> ExecutionResult:
    stdout, t1 = truncate_output(res.stdout, max_output_bytes)
    stderr, t2 = truncate_output(res.stderr, max_output_bytes)
    comp, t3 = truncate_output(res.compile_output, max_output_bytes)
    return res.model_copy(update={
        "stdout": stdout,
        "stderr": stderr,
        "compile_output": comp,
        "truncated": res.truncated or t1 or t2 or t3,
        "warning": warning or res.warning,
    })


class OnlineCompilerProvider:
    """OnlineCompiler.io REST API provider (bare API key in Authorization header)."""

    name = "onlinecompiler"

    def __init__(
        self,
        base_url: str,
        api_key: str,
        timeout_seconds: float = 10.0,
        transport: Optional[httpx.AsyncBaseTransport] = None,
    ):
        self.base_url = base_url.rstrip("/")
        self.api_key = api_key
        self.timeout_seconds = timeout_seconds
        self.transport = transport

    async def execute(self, request: ExecutionRequest) -> ExecutionResult:
        if not self.api_key:
            return ExecutionResult(
                status="provider_error",
                stderr="ONLINECOMPILER_API_KEY is not configured.",
                provider=self.name,
            )
        spec = SUPPORTED_LANGUAGES[request.language]
        flags = validate_compiler_flags(request.compiler_flags or spec.default_compiler_flags)
        payload: Dict[str, Any] = {
            "compiler": spec.onlinecompiler_id,
            "code": request.source_code,
            "input": request.stdin or "",
        }
        if flags:
            payload["options"] = " ".join(flags)

        headers = {
            # OnlineCompiler API requires the bare key directly without 'Bearer '
            "Authorization": self.api_key,
            "Content-Type": "application/json",
        }
        url = f"{self.base_url}/api/run-code-sync/"

        try:
            async with httpx.AsyncClient(
                timeout=max(self.timeout_seconds, request.time_limit_sec + 5.0),
                transport=self.transport,
            ) as client:
                resp = await client.post(url, json=payload, headers=headers)
                if resp.status_code == 429:
                    await asyncio.sleep(0.4 + random.uniform(0.1, 0.4))
                    resp = await client.post(url, json=payload, headers=headers)

            if resp.status_code >= 400:
                err_msg = f"OnlineCompiler HTTP {resp.status_code}: {resp.text[:300]}"
                return ExecutionResult(
                    status="provider_error",
                    stderr=err_msg,
                    provider=self.name,
                )

            data = resp.json()
            exit_code = data.get("exit_code")
            stdout = str(data.get("output") or data.get("stdout") or "")
            stderr = str(data.get("error") or data.get("stderr") or "")
            compile_out = str(data.get("compile_output") or "")
            raw_status = str(data.get("status") or "").lower()

            time_ms = data.get("time_ms")
            if time_ms is None and data.get("time") is not None:
                try:
                    time_ms = int(float(data["time"]) * 1000)
                except (TypeError, ValueError):
                    time_ms = None
            memory_kb = data.get("memory_kb") or data.get("memory")
            try:
                memory_kb = int(memory_kb) if memory_kb is not None else None
            except (TypeError, ValueError):
                memory_kb = None

            if "compile" in raw_status or (compile_out and exit_code not in (0, None)):
                status = "compile_error"
            elif (
                raw_status == "error"
                and exit_code not in (0, None)
                and request.language in ("c", "cpp", "java")
                and (time_ms in (0, None))
                and (memory_kb in (0, None))
                and stderr
            ):
                status = "compile_error"
                compile_out = stderr
                stderr = ""
            elif "time" in raw_status or "tle" in raw_status:
                status = "tle"
            elif "mem" in raw_status or "mle" in raw_status:
                status = "mle"
            elif exit_code not in (0, None) or (stderr and not stdout):
                status = "runtime_error"
            else:
                status = "accepted"

            return ExecutionResult(
                status=status,
                stdout=stdout,
                stderr=stderr,
                compile_output=compile_out,
                exit_code=exit_code if isinstance(exit_code, int) else (0 if status == "accepted" else 1),
                time_ms=time_ms,
                memory_kb=memory_kb,
                provider=self.name,
            )
        except Exception as exc:
            logger.warning("OnlineCompiler execution failed: %s", exc)
            return ExecutionResult(
                status="provider_error",
                stderr=_unreachable_message(exc),
                provider=self.name,
            )

    async def get_usage(self) -> Dict[str, Any]:
        """Fetch active account quota from OnlineCompiler.io."""
        if not self.api_key:
            return {"configured": False}
        async with httpx.AsyncClient(timeout=5.0, transport=self.transport) as client:
            resp = await client.get(
                f"{self.base_url}/api/usage/",
                headers={"Authorization": self.api_key},
            )
            resp.raise_for_status()
            return resp.json()


class Judge0Provider:
    """Judge0 CE / RapidAPI fallback provider."""

    name = "judge0"

    def __init__(
        self,
        base_url: str,
        api_key: str = "",
        rapidapi_host: str = "",
        timeout_seconds: float = 10.0,
        transport: Optional[httpx.AsyncBaseTransport] = None,
    ):
        self.base_url = base_url.rstrip("/")
        self.api_key = api_key
        self.rapidapi_host = rapidapi_host
        self.timeout_seconds = timeout_seconds
        self.transport = transport

    @staticmethod
    def _b64(text: str) -> str:
        return base64.b64encode(text.encode("utf-8")).decode("ascii")

    @staticmethod
    def _unb64(val: Optional[str]) -> str:
        if not val:
            return ""
        try:
            return base64.b64decode(val).decode("utf-8", errors="replace")
        except Exception:
            return str(val)

    async def execute(self, request: ExecutionRequest) -> ExecutionResult:
        spec = SUPPORTED_LANGUAGES[request.language]
        flags = validate_compiler_flags(request.compiler_flags or spec.default_compiler_flags)
        headers: Dict[str, str] = {"Content-Type": "application/json"}
        if self.rapidapi_host and self.api_key:
            headers["X-RapidAPI-Key"] = self.api_key
            headers["X-RapidAPI-Host"] = self.rapidapi_host
        elif self.api_key:
            headers["X-Auth-Token"] = self.api_key

        payload: Dict[str, Any] = {
            "language_id": spec.judge0_id,
            "source_code": self._b64(request.source_code),
            "stdin": self._b64(request.stdin or ""),
            "cpu_time_limit": request.time_limit_sec,
            "memory_limit": request.memory_limit_mb * 1024,
        }
        if flags:
            payload["compiler_options"] = " ".join(flags)

        try:
            async with httpx.AsyncClient(
                timeout=max(self.timeout_seconds, request.time_limit_sec + 5.0),
                transport=self.transport,
            ) as client:
                resp = await client.post(
                    f"{self.base_url}/submissions?base64_encoded=true&wait=true",
                    json=payload,
                    headers=headers,
                )
                if resp.status_code >= 400:
                    return ExecutionResult(
                        status="provider_error",
                        stderr=f"Judge0 HTTP {resp.status_code}: {resp.text[:300]}",
                        provider=self.name,
                    )
                data = resp.json()
                token = data.get("token")
                status_id = (data.get("status") or {}).get("id")
                for _ in range(8):
                    if status_id not in (1, 2) or not token:
                        break
                    await asyncio.sleep(0.5)
                    poll = await client.get(
                        f"{self.base_url}/submissions/{token}?base64_encoded=true",
                        headers=headers,
                    )
                    if poll.status_code >= 400:
                        break
                    data = poll.json()
                    status_id = (data.get("status") or {}).get("id")

            stdout = self._unb64(data.get("stdout"))
            stderr = self._unb64(data.get("stderr"))
            compile_out = self._unb64(data.get("compile_output"))
            if status_id == 6:
                status = "compile_error"
            elif status_id == 5:
                status = "tle"
            elif status_id == 3:
                status = "accepted"
            elif status_id in (7, 8, 9, 10, 11, 12):
                status = "runtime_error"
            elif status_id == 13:
                status = "provider_error"
            else:
                status = "runtime_error" if stderr else "accepted"

            time_ms = None
            if data.get("time") is not None:
                try:
                    time_ms = int(float(data["time"]) * 1000)
                except (TypeError, ValueError):
                    pass
            return ExecutionResult(
                status=status,
                stdout=stdout,
                stderr=stderr,
                compile_output=compile_out,
                exit_code=0 if status == "accepted" else 1,
                time_ms=time_ms,
                memory_kb=data.get("memory"),
                provider=self.name,
            )
        except Exception as exc:
            logger.warning("Judge0 execution failed: %s", exc)
            return ExecutionResult(
                status="provider_error",
                stderr=_unreachable_message(exc),
                provider=self.name,
            )


class E2BProvider:
    """E2B Firecracker MicroVM provider for OS/systems workloads (fork, pthread, pipes)."""

    name = "e2b"
    _semaphores: Dict[int, asyncio.Semaphore] = {}

    def __init__(
        self,
        api_url: str,
        api_key: str,
        template_id: str = "base",
        max_concurrent: int = 8,
        timeout_seconds: float = 15.0,
        transport: Optional[httpx.AsyncBaseTransport] = None,
    ):
        self.api_url = api_url.rstrip("/")
        self.api_key = api_key
        self.template_id = template_id
        self.max_concurrent = max_concurrent
        self.timeout_seconds = timeout_seconds
        self.transport = transport

    def _get_semaphore(self) -> asyncio.Semaphore:
        loop_id = id(asyncio.get_running_loop())
        sem = self._semaphores.get(loop_id)
        if sem is None:
            sem = asyncio.Semaphore(self.max_concurrent)
            self._semaphores[loop_id] = sem
        return sem

    def _build_compile_and_run_commands(self, request: ExecutionRequest) -> tuple[Optional[str], str]:
        spec = SUPPORTED_LANGUAGES[request.language]
        flags = validate_compiler_flags(request.compiler_flags or spec.default_compiler_flags)
        flags_str = " ".join(flags)
        file_path = f"/tmp/work/{spec.file_name}"
        if request.language == "python":
            return None, f"python3 {file_path}"
        if request.language == "c":
            return f"gcc {file_path} -o /tmp/work/a.out {flags_str}".strip(), "/tmp/work/a.out"
        if request.language == "cpp":
            return f"g++ {file_path} -o /tmp/work/a.out {flags_str}".strip(), "/tmp/work/a.out"
        if request.language == "java":
            return f"javac -d /tmp/work {file_path}", "java -cp /tmp/work Main"
        raise ValueError(f"Unsupported language for E2B: {request.language}")

    async def execute(self, request: ExecutionRequest) -> ExecutionResult:
        results = await self.execute_batch(
            request,
            [TestCaseSpec(id="single", name="Run", stdin=request.stdin, expected_output="")],
        )
        return results[0]

    async def execute_batch(
        self,
        request: ExecutionRequest,
        test_cases: List[TestCaseSpec],
    ) -> List[ExecutionResult]:
        if not self.api_key:
            return [
                ExecutionResult(
                    status="provider_error",
                    stderr="E2B_API_KEY is not configured.",
                    provider=self.name,
                )
                for _ in test_cases
            ]

        spec = SUPPORTED_LANGUAGES[request.language]
        compile_cmd, run_cmd = self._build_compile_and_run_commands(request)
        headers = {"X-API-Key": self.api_key, "Content-Type": "application/json"}
        sandbox_id: Optional[str] = None

        async with self._get_semaphore():
            async with httpx.AsyncClient(
                timeout=max(self.timeout_seconds, request.time_limit_sec + 10.0),
                transport=self.transport,
            ) as client:
                try:
                    # 1. Create ONE MicroVM for the entire batch
                    create_resp = await client.post(
                        f"{self.api_url}/sandboxes",
                        json={"templateID": self.template_id, "timeout": 60},
                        headers=headers,
                    )
                    if create_resp.status_code >= 400:
                        err = ExecutionResult(
                            status="provider_error",
                            stderr=f"E2B create HTTP {create_resp.status_code}: {create_resp.text[:300]}",
                            provider=self.name,
                        )
                        return [err for _ in test_cases]
                    sbx = create_resp.json()
                    sandbox_id = sbx.get("sandboxID") or sbx.get("sandboxId") or sbx.get("id")
                    if not sandbox_id:
                        err = ExecutionResult(
                            status="provider_error",
                            stderr="E2B did not return a sandboxID.",
                            provider=self.name,
                        )
                        return [err for _ in test_cases]
                    envd_token = sbx.get("envdAccessToken") or ""
                    envd_domain = sbx.get("domain") or "e2b.app"
                    envd_url = f"https://49983-{sandbox_id}.{envd_domain}"

                    # 2. Write source file once
                    b64_src = base64.b64encode(request.source_code.encode("utf-8")).decode("ascii")
                    await self._run_vm_cmd(
                        client, envd_url, sandbox_id, envd_token,
                        f"mkdir -p /tmp/work && echo {b64_src} | base64 -d > /tmp/work/{spec.file_name}",
                        timeout_sec=10.0,
                    )

                    # 3. Compile once if compiled language
                    if compile_cmd:
                        comp_res = await self._run_vm_cmd(
                            client, envd_url, sandbox_id, envd_token, compile_cmd, timeout_sec=15.0
                        )
                        if comp_res.get("exitCode", 0) != 0:
                            comp_err = ExecutionResult(
                                status="compile_error",
                                compile_output=str(comp_res.get("stderr") or comp_res.get("stdout") or "Compilation failed."),
                                exit_code=comp_res.get("exitCode", 1),
                                provider=self.name,
                            )
                            return [comp_err for _ in test_cases]

                    # 4. Run each test case inside the same MicroVM
                    outcomes: List[ExecutionResult] = []
                    timeout_sec = max(1, int(round(request.time_limit_sec)))
                    for tc in test_cases:
                        b64_in = base64.b64encode((tc.stdin or "").encode("utf-8")).decode("ascii")
                        cmd = (
                            f"printf '%s' '{b64_in}' | base64 -d | "
                            f"timeout {timeout_sec}s {run_cmd}"
                        )
                        t0 = time.monotonic()
                        run_res = await self._run_vm_cmd(
                            client, envd_url, sandbox_id, envd_token, cmd, timeout_sec=timeout_sec + 3.0
                        )
                        elapsed_ms = int((time.monotonic() - t0) * 1000)
                        exit_code = int(run_res.get("exitCode", 0))
                        stdout = str(run_res.get("stdout") or "")
                        stderr = str(run_res.get("stderr") or "")
                        if exit_code == 124:
                            status = "tle"
                        elif exit_code != 0:
                            status = "runtime_error"
                        else:
                            status = "accepted"
                        outcomes.append(
                            ExecutionResult(
                                status=status,
                                stdout=stdout,
                                stderr=stderr,
                                exit_code=exit_code,
                                time_ms=elapsed_ms,
                                provider=self.name,
                            )
                        )
                    return outcomes
                except Exception as exc:
                    logger.warning("E2B batch execution failed: %s", exc)
                    err = ExecutionResult(
                        status="provider_error",
                        stderr=_unreachable_message(exc),
                        provider=self.name,
                    )
                    return [err for _ in test_cases]
                finally:
                    # CRITICAL: Always destroy sandbox immediately so Hobby credits never idle-drain
                    if sandbox_id:
                        try:
                            await client.delete(
                                f"{self.api_url}/sandboxes/{sandbox_id}",
                                headers=headers,
                            )
                        except Exception as kill_exc:
                            logger.warning("Failed to delete E2B sandbox %s: %s", sandbox_id, kill_exc)

    async def _run_vm_cmd(
        self,
        client: httpx.AsyncClient,
        envd_url: str,
        sandbox_id: str,
        envd_token: str,
        cmd: str,
        timeout_sec: float,
    ) -> Dict[str, Any]:
        import json as _json

        payload = {"process": {"cmd": "bash", "args": ["-lc", cmd]}}
        body_bytes = _json.dumps(payload).encode("utf-8")
        framed = struct.pack(">BI", 0, len(body_bytes)) + body_bytes
        envd_headers = {
            "Content-Type": "application/connect+json",
            "Connect-Protocol-Version": "1",
            "X-Access-Token": envd_token,
            "E2b-Sandbox-Id": sandbox_id,
            "E2b-Sandbox-Port": "49983",
        }
        resp = await client.post(
            f"{envd_url}/process.Process/Start",
            content=framed,
            headers=envd_headers,
            timeout=timeout_sec + 5.0,
        )
        if resp.status_code >= 400:
            return {"exitCode": 1, "stdout": "", "stderr": f"E2B envd HTTP {resp.status_code}: {resp.text[:200]}"}

        raw = resp.content
        stdout_chunks: List[str] = []
        stderr_chunks: List[str] = []
        exit_code = 0
        pos = 0
        while pos + 5 <= len(raw):
            _, length = struct.unpack(">BI", raw[pos : pos + 5])
            pos += 5
            chunk = raw[pos : pos + length]
            pos += length
            if not chunk:
                continue
            try:
                frame = _json.loads(chunk.decode("utf-8", errors="replace"))
            except Exception:
                continue
            ev = frame.get("event") or {}
            data_ev = ev.get("data") or {}
            if data_ev.get("stdout"):
                stdout_chunks.append(base64.b64decode(data_ev["stdout"]).decode("utf-8", errors="replace"))
            if data_ev.get("stderr"):
                stderr_chunks.append(base64.b64decode(data_ev["stderr"]).decode("utf-8", errors="replace"))
            end_ev = ev.get("end")
            if isinstance(end_ev, dict):
                if "exitCode" in end_ev:
                    exit_code = int(end_ev["exitCode"])
                else:
                    status_str = str(end_ev.get("status") or "")
                    m = re.search(r"exit status (\d+)", status_str)
                    if m:
                        exit_code = int(m.group(1))
                    elif end_ev.get("error"):
                        exit_code = 1
        return {
            "exitCode": exit_code,
            "stdout": "".join(stdout_chunks),
            "stderr": "".join(stderr_chunks),
        }


class MockCodeProvider:
    """Safe deterministic code execution simulator for tests and offline demos."""

    name = "mock"

    async def execute(self, request: ExecutionRequest) -> ExecutionResult:
        validate_compiler_flags(request.compiler_flags or "")
        code = request.source_code or ""
        if "SYNTAX_ERROR" in code or not code.strip():
            return ExecutionResult(
                status="compile_error",
                compile_output="SyntaxError: invalid syntax detected by sandbox compiler.",
                exit_code=1,
                time_ms=12,
                memory_kb=1024,
                provider=self.name,
            )
        if "INFINITE_LOOP" in code:
            return ExecutionResult(
                status="tle",
                stderr="Time Limit Exceeded",
                exit_code=124,
                time_ms=int(request.time_limit_sec * 1000),
                memory_kb=2048,
                provider=self.name,
            )
        if "RUNTIME_ERROR" in code or "1/0" in code:
            return ExecutionResult(
                status="runtime_error",
                stderr="ZeroDivisionError: division by zero",
                exit_code=1,
                time_ms=15,
                memory_kb=2048,
                provider=self.name,
            )

        # Support deterministic test directives like: # MOCK_OUTPUT: <text> or // MOCK_OUTPUT: <text>
        directive = re.search(r"(?:#|//)\s*MOCK_OUTPUT:\s*(.+)", code)
        if directive:
            out = directive.group(1).replace("\\n", "\n")
            if "{stdin}" in out:
                out = out.replace("{stdin}", (request.stdin or "").strip())
            return ExecutionResult(
                status="accepted",
                stdout=out,
                exit_code=0,
                time_ms=18,
                memory_kb=4096,
                provider=self.name,
            )

        # Extract simple static print/printf/cout/println literals for realistic demos
        literals = re.findall(
            r'(?:print|printf|System\.out\.println)\s*\(\s*["\']([^"\']*)["\']',
            code,
        )
        if not literals:
            literals = re.findall(r'cout\s*<<\s*["\']([^"\']*)["\']', code)
        if literals:
            joined = "\n".join(lit.replace("\\n", "") for lit in literals)
            return ExecutionResult(
                status="accepted",
                stdout=joined,
                exit_code=0,
                time_ms=21,
                memory_kb=4096,
                provider=self.name,
            )

        # Fallback: echo stdin if present, otherwise empty accepted output
        return ExecutionResult(
            status="accepted",
            stdout=(request.stdin or "").strip(),
            exit_code=0,
            time_ms=15,
            memory_kb=3072,
            provider=self.name,
        )


# Bounded in-memory rate-limit fallback when Redis is unavailable
_rate_memory: Dict[str, List[float]] = {}


async def check_code_run_rate_limit(
    user_id: int,
    assignment_id: int,
    *,
    is_staff: bool = False,
) -> tuple[bool, int, str]:
    """Enforce per-student cooldown and hourly run cap via Redis (with in-memory fallback)."""
    if is_staff:
        return True, 0, ""

    settings = get_settings()
    cooldown = max(1, int(settings.CODE_RUN_COOLDOWN_SECONDS))
    hourly_limit = max(1, int(settings.CODE_RUN_HOURLY_LIMIT))
    now = time.time()

    cooldown_key = f"code_cd:{user_id}:{assignment_id}"
    hourly_key = f"code_hr:{user_id}:{assignment_id}"

    try:
        r = await get_redis()
        if r is not None:
            ttl = await r.ttl(cooldown_key)
            if ttl and ttl > 0:
                return False, int(ttl), f"Please wait {int(ttl)}s before running code again."
            count = await r.incr(hourly_key)
            if count == 1:
                await r.expire(hourly_key, 3600)
            if count > hourly_limit:
                hr_ttl = await r.ttl(hourly_key)
                return False, max(1, int(hr_ttl or 60)), f"Hourly run limit ({hourly_limit}/hr) reached for this assignment."
            await r.set(cooldown_key, "1", ex=cooldown)
            return True, 0, ""
    except Exception as exc:
        logger.warning("Redis rate-limit fallback activated: %s", exc)

    bucket_key = f"{user_id}:{assignment_id}"
    timestamps = [ts for ts in _rate_memory.get(bucket_key, []) if now - ts < 3600.0]
    if timestamps:
        since_last = now - timestamps[-1]
        if since_last < cooldown:
            wait_sec = max(1, int(round(cooldown - since_last)))
            return False, wait_sec, f"Please wait {wait_sec}s before running code again."
    if len(timestamps) >= hourly_limit:
        wait_sec = max(1, int(round(3600.0 - (now - timestamps[0]))))
        return False, wait_sec, f"Hourly run limit ({hourly_limit}/hr) reached for this assignment."
    timestamps.append(now)
    _rate_memory[bucket_key] = timestamps
    if len(_rate_memory) > 5000:
        _rate_memory.clear()
    return True, 0, ""


class CodeExecutionService:
    """Routes code execution requests by runtime profile & runs test suites cleanly."""

    def __init__(self, settings: Optional[Any] = None):
        self.settings = settings or get_settings()

    def resolve_provider(self, execution_profile: str = "standard") -> tuple[CodeExecutionProvider, Optional[str]]:
        pref = (self.settings.CODE_EXECUTION_PROVIDER or "auto").lower()
        profile = (execution_profile or "standard").lower()

        if pref == "mock":
            return MockCodeProvider(), None
        if pref == "onlinecompiler":
            return OnlineCompilerProvider(
                self.settings.ONLINECOMPILER_URL,
                self.settings.ONLINECOMPILER_API_KEY,
                self.settings.JUDGE0_TIMEOUT_SECONDS,
            ), None
        if pref == "e2b":
            return E2BProvider(
                self.settings.E2B_API_URL,
                self.settings.E2B_API_KEY,
                self.settings.E2B_TEMPLATE_ID,
                self.settings.E2B_MAX_CONCURRENT_SANDBOXES,
                self.settings.JUDGE0_TIMEOUT_SECONDS,
            ), None
        if pref == "judge0":
            return Judge0Provider(
                self.settings.JUDGE0_URL,
                self.settings.JUDGE0_API_KEY,
                self.settings.JUDGE0_RAPIDAPI_HOST,
                self.settings.JUDGE0_TIMEOUT_SECONDS,
            ), None

        # Auto routing by execution_profile
        if profile == "systems_os":
            if self.settings.E2B_API_KEY:
                return E2BProvider(
                    self.settings.E2B_API_URL,
                    self.settings.E2B_API_KEY,
                    self.settings.E2B_TEMPLATE_ID,
                    self.settings.E2B_MAX_CONCURRENT_SANDBOXES,
                    self.settings.JUDGE0_TIMEOUT_SECONDS,
                ), None
            warning = "E2B_API_KEY not configured; falling back from OS Kernel MicroVM to standard sandbox."
            if self.settings.ONLINECOMPILER_API_KEY:
                return OnlineCompilerProvider(
                    self.settings.ONLINECOMPILER_URL,
                    self.settings.ONLINECOMPILER_API_KEY,
                    self.settings.JUDGE0_TIMEOUT_SECONDS,
                ), warning
            if self.settings.JUDGE0_API_KEY or "localhost" not in self.settings.JUDGE0_URL:
                return Judge0Provider(
                    self.settings.JUDGE0_URL,
                    self.settings.JUDGE0_API_KEY,
                    self.settings.JUDGE0_RAPIDAPI_HOST,
                    self.settings.JUDGE0_TIMEOUT_SECONDS,
                ), warning
            return OnlineCompilerProvider(
                self.settings.ONLINECOMPILER_URL,
                self.settings.ONLINECOMPILER_API_KEY,
                self.settings.JUDGE0_TIMEOUT_SECONDS,
            ), warning

        # standard & data_science
        if self.settings.ONLINECOMPILER_API_KEY:
            return OnlineCompilerProvider(
                self.settings.ONLINECOMPILER_URL,
                self.settings.ONLINECOMPILER_API_KEY,
                self.settings.JUDGE0_TIMEOUT_SECONDS,
            ), None
        if self.settings.E2B_API_KEY:
            return E2BProvider(
                self.settings.E2B_API_URL,
                self.settings.E2B_API_KEY,
                self.settings.E2B_TEMPLATE_ID,
                self.settings.E2B_MAX_CONCURRENT_SANDBOXES,
                self.settings.JUDGE0_TIMEOUT_SECONDS,
            ), None
        if self.settings.JUDGE0_API_KEY:
            return Judge0Provider(
                self.settings.JUDGE0_URL,
                self.settings.JUDGE0_API_KEY,
                self.settings.JUDGE0_RAPIDAPI_HOST,
                self.settings.JUDGE0_TIMEOUT_SECONDS,
            ), None
        return OnlineCompilerProvider(
            self.settings.ONLINECOMPILER_URL,
            self.settings.ONLINECOMPILER_API_KEY,
            self.settings.JUDGE0_TIMEOUT_SECONDS,
        ), "No hosted sandbox API key configured (set ONLINECOMPILER_API_KEY or E2B_API_KEY)."

    def validate_request(self, request: ExecutionRequest) -> None:
        if request.language not in SUPPORTED_LANGUAGES:
            raise ValueError(f"Unsupported language '{request.language}'.")
        if request.execution_profile not in EXECUTION_PROFILES:
            raise ValueError(f"Unsupported execution profile '{request.execution_profile}'.")
        if len((request.source_code or "").encode("utf-8")) > self.settings.CODE_MAX_SOURCE_BYTES:
            raise ValueError(f"Source code exceeds {self.settings.CODE_MAX_SOURCE_BYTES} byte limit.")
        if len((request.stdin or "").encode("utf-8")) > self.settings.CODE_MAX_STDIN_BYTES:
            raise ValueError(f"Custom stdin exceeds {self.settings.CODE_MAX_STDIN_BYTES} byte limit.")
        validate_compiler_flags(request.compiler_flags)

    async def run_code(self, request: ExecutionRequest) -> ExecutionResult:
        self.validate_request(request)
        provider, warning = self.resolve_provider(request.execution_profile)
        raw = await provider.execute(request)
        return _finalize_result(raw, self.settings.CODE_MAX_OUTPUT_BYTES, warning=warning)

    async def run_test_suite(
        self,
        request: ExecutionRequest,
        test_cases: List[TestCaseSpec],
    ) -> TestSuiteResult:
        self.validate_request(request)
        if not test_cases:
            single = await self.run_code(request)
            return TestSuiteResult(
                status=single.status,
                provider=single.provider,
                passed_count=1 if single.status == "accepted" else 0,
                total_count=0,
                weighted_score_pct=100.0 if single.status == "accepted" else 0.0,
                compile_error=single.compile_output,
                total_time_ms=single.time_ms or 0,
                max_memory_kb=single.memory_kb,
                warning=single.warning,
            )

        provider, warning = self.resolve_provider(request.execution_profile)

        raw_results: List[ExecutionResult]
        if isinstance(provider, E2BProvider):
            raw_results = await provider.execute_batch(request, test_cases)
        else:
            # Run test case 1 first and short-circuit immediately on compile error
            first_req = request.model_copy(update={"stdin": test_cases[0].stdin})
            first_res = await provider.execute(first_req)
            if first_res.status == "compile_error":
                raw_results = [first_res for _ in test_cases]
            elif first_res.status == "provider_error":
                raw_results = [first_res for _ in test_cases]
            else:
                sem = asyncio.Semaphore(4)

                async def _run_one(tc: TestCaseSpec) -> ExecutionResult:
                    async with sem:
                        return await provider.execute(request.model_copy(update={"stdin": tc.stdin}))

                rest_results = await asyncio.gather(*(_run_one(tc) for tc in test_cases[1:]))
                raw_results = [first_res, *rest_results]

        outcomes: List[TestCaseOutcome] = []
        passed_count = 0
        passed_weight = 0.0
        total_weight = sum(tc.weight for tc in test_cases)
        total_time_ms = 0
        max_memory_kb: Optional[int] = None
        compile_err = ""
        has_provider_err = False
        has_tle = False
        has_runtime_err = False

        for tc, raw in zip(test_cases, raw_results):
            res = _finalize_result(raw, self.settings.CODE_MAX_OUTPUT_BYTES, warning=warning)
            if res.time_ms:
                total_time_ms += res.time_ms
            if res.memory_kb is not None:
                max_memory_kb = max(max_memory_kb or 0, res.memory_kb)
            if res.status == "compile_error" and not compile_err:
                compile_err = res.compile_output or res.stderr
            if res.status == "provider_error":
                has_provider_err = True
            elif res.status == "tle":
                has_tle = True
            elif res.status == "runtime_error":
                has_runtime_err = True

            if tc.exact_match:
                matched = res.status == "accepted" and res.stdout == tc.expected_output
            else:
                matched = (
                    res.status == "accepted"
                    and normalize_output(res.stdout) == normalize_output(tc.expected_output)
                )

            if matched:
                passed_count += 1
                passed_weight += tc.weight
                tc_status = "accepted"
            elif res.status in ("compile_error", "runtime_error", "tle", "mle", "provider_error"):
                tc_status = res.status
            else:
                tc_status = "wrong_answer"

            outcomes.append(
                TestCaseOutcome(
                    id=tc.id,
                    name=tc.name,
                    is_hidden=tc.is_hidden,
                    weight=tc.weight,
                    passed=matched,
                    status=tc_status,
                    stdin=tc.stdin,
                    expected_output=tc.expected_output,
                    actual_output=res.stdout,
                    stderr=res.stderr or res.compile_output,
                    time_ms=res.time_ms,
                    memory_kb=res.memory_kb,
                )
            )

        if compile_err:
            suite_status = "compile_error"
        elif has_provider_err:
            suite_status = "provider_error"
        elif passed_count == len(test_cases):
            suite_status = "accepted"
        elif has_tle:
            suite_status = "tle"
        elif has_runtime_err:
            suite_status = "runtime_error"
        else:
            suite_status = "wrong_answer"

        weighted_pct = round((passed_weight / total_weight) * 100.0, 2) if total_weight > 0 else 0.0
        return TestSuiteResult(
            status=suite_status,
            provider=provider.name,
            passed_count=passed_count,
            total_count=len(test_cases),
            weighted_score_pct=weighted_pct,
            compile_error=compile_err,
            total_time_ms=total_time_ms,
            max_memory_kb=max_memory_kb,
            warning=warning or (raw_results[0].warning if raw_results else None),
            outcomes=outcomes,
        )
