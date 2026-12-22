"""ProfessorOS – Code Execution & Compiler API endpoints."""

from __future__ import annotations

import json
from typing import Annotated, Any, Dict, List, Optional

from fastapi import APIRouter, Depends, HTTPException, Response
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.v1.submissions import (
    _get_timed_attempt,
    _verify_student_assignment,
    validate_timed_submission_attempt,
)
from app.config.settings import get_settings
from app.core.auth_guards import course_role
from app.core.dependencies import get_current_user, require_roles
from app.db.base import get_db
from app.models.assignment import Assignment
from app.models.code_execution import CodeExecutionRun
from app.models.user import User
from app.services.assignment_service import AssignmentService
from app.services.code_execution import (
    EXECUTION_PROFILES,
    SUPPORTED_LANGUAGES,
    CodeExecutionService,
    ExecutionRequest,
    TestCaseSpec,
    check_code_run_rate_limit,
)

router = APIRouter(tags=["Code Execution"])


class CodeRunRequest(BaseModel):
    question_index: int = Field(default=0, ge=0)
    language: str
    source_code: str = Field(..., max_length=200_000)
    mode: str = Field(default="custom", pattern="^(custom|sample_tests)$")
    custom_stdin: str = Field(default="", max_length=65_536)


class DraftTestCasePayload(BaseModel):
    id: str = ""
    name: str = "Test Case"
    stdin: str = ""
    expected_output: str = ""
    weight: float = Field(default=1.0, gt=0)
    is_hidden: bool = False
    exact_match: bool = False


class VerifyDraftRequest(BaseModel):
    language: str
    source_code: str = Field(..., max_length=200_000)
    execution_profile: str = "standard"
    time_limit_sec: float = Field(default=5.0, gt=0.1, le=30.0)
    memory_limit_mb: int = Field(default=256, ge=32, le=2048)
    compiler_flags: str = ""
    test_cases: List[DraftTestCasePayload] = Field(default_factory=list)


def extract_coding_question_config(
    assignment: Assignment,
    question_index: int = 0,
) -> Dict[str, Any]:
    """Extract normalized coding configuration for the requested question index."""
    desc = getattr(assignment, "description", "") or ""
    default_cfg: Dict[str, Any] = {
        "allowed_languages": list(SUPPORTED_LANGUAGES.keys()),
        "default_language": "python",
        "execution_profile": "standard",
        "time_limit_sec": 5.0,
        "memory_limit_mb": 256,
        "compiler_flags": "",
        "test_cases": [],
    }
    if not desc.strip().startswith("{"):
        return default_cfg

    try:
        data = json.loads(desc)
    except Exception:
        return default_cfg
    if not isinstance(data, dict):
        return default_cfg

    questions = data.get("questions") or []
    if not isinstance(questions, list) or not questions:
        return {
            **default_cfg,
            "allowed_languages": data.get("allowed_languages") or default_cfg["allowed_languages"],
            "default_language": data.get("default_language") or "python",
            "execution_profile": data.get("execution_profile") or "standard",
            "time_limit_sec": float(data.get("time_limit_sec") or 5.0),
            "memory_limit_mb": int(data.get("memory_limit_mb") or 256),
            "compiler_flags": str(data.get("compiler_flags") or ""),
            "test_cases": data.get("test_cases") or [],
        }

    if question_index >= len(questions):
        raise ValueError(f"Question index {question_index} is out of range.")

    q = questions[question_index]
    if not isinstance(q, dict):
        return default_cfg

    q_type = str(q.get("type") or data.get("type") or getattr(assignment, "type", "")).lower()
    if "." in q_type:
        q_type = q_type.split(".")[-1]
    if q_type not in ("coding", "programming"):
        raise ValueError(f"Question {question_index + 1} is not a coding question.")

    return {
        "allowed_languages": q.get("allowed_languages") or data.get("allowed_languages") or default_cfg["allowed_languages"],
        "default_language": q.get("default_language") or data.get("default_language") or "python",
        "execution_profile": q.get("execution_profile") or data.get("execution_profile") or "standard",
        "time_limit_sec": float(q.get("time_limit_sec") or data.get("time_limit_sec") or 5.0),
        "memory_limit_mb": int(q.get("memory_limit_mb") or data.get("memory_limit_mb") or 256),
        "compiler_flags": str(q.get("compiler_flags") or data.get("compiler_flags") or ""),
        "test_cases": q.get("test_cases") or [],
    }


def _to_test_specs(raw_cases: List[Dict[str, Any]], *, include_hidden: bool) -> List[TestCaseSpec]:
    specs: List[TestCaseSpec] = []
    for idx, tc in enumerate(raw_cases):
        if not isinstance(tc, dict):
            continue
        is_hidden = bool(tc.get("is_hidden") or tc.get("hidden"))
        if is_hidden and not include_hidden:
            continue
        specs.append(
            TestCaseSpec(
                id=str(tc.get("id") or f"tc_{idx + 1}"),
                name=str(tc.get("name") or f"Test Case {idx + 1}"),
                stdin=str(tc.get("stdin") or ""),
                expected_output=str(tc.get("expected_output") or ""),
                weight=float(tc.get("weight") or 1.0),
                is_hidden=is_hidden,
                exact_match=bool(tc.get("exact_match", False)),
            )
        )
    return specs


@router.get("/code/languages")
async def get_supported_languages(
    user: Annotated[User, Depends(get_current_user)],
):
    """Return supported programming languages, starter templates, and execution profiles."""
    settings = get_settings()
    return {
        "languages": [
            {
                "id": spec.id,
                "name": spec.name,
                "file_name": spec.file_name,
                "extension": spec.extension,
                "default_compiler_flags": spec.default_compiler_flags,
                "default_starter_code": spec.default_starter_code,
            }
            for spec in SUPPORTED_LANGUAGES.values()
        ],
        "profiles": list(EXECUTION_PROFILES.values()),
        "provider_configured": bool(
            settings.ONLINECOMPILER_API_KEY
            or settings.E2B_API_KEY
            or settings.JUDGE0_API_KEY
            or settings.CODE_EXECUTION_PROVIDER.lower() == "mock"
        ),
        "os_sandbox_configured": bool(
            settings.E2B_API_KEY or settings.CODE_EXECUTION_PROVIDER.lower() == "mock"
        ),
    }


@router.post("/courses/{course_id}/assignments/{aid}/code/run")
async def run_assignment_code(
    course_id: int,
    aid: int,
    body: CodeRunRequest,
    response: Response,
    user: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    """Compile and execute code against custom stdin or visible sample test cases."""
    is_staff = await course_role(db, course_id, user) in ("professor", "admin", "ta")
    active_attempt = None

    if not is_staff:
        assignment = await _verify_student_assignment(course_id, aid, user, db)
        if getattr(assignment, "time_limit_minutes", None):
            active_attempt = await _get_timed_attempt(aid, user.id, db)
            try:
                validate_timed_submission_attempt(assignment, active_attempt, allow_expired=False)
            except ValueError as exc:
                raise HTTPException(status_code=400, detail=str(exc)) from exc
    else:
        try:
            assignment = await AssignmentService(db).verify_assignment_access(aid, user)
            if assignment.course_id != course_id:
                raise PermissionError("Assignment not found in this course.")
        except PermissionError as exc:
            raise HTTPException(status_code=403, detail=str(exc)) from exc
        except ValueError as exc:
            raise HTTPException(status_code=404, detail=str(exc)) from exc

    try:
        q_cfg = extract_coding_question_config(assignment, body.question_index)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc

    allowed_langs = [str(l).lower() for l in (q_cfg.get("allowed_languages") or [])]
    if allowed_langs and body.language not in allowed_langs:
        raise HTTPException(
            status_code=400,
            detail=f"Language '{body.language}' is not allowed for this question (allowed: {', '.join(allowed_langs)}).",
        )

    allowed, retry_after, limit_reason = await check_code_run_rate_limit(
        user.id, aid, is_staff=is_staff
    )
    if not allowed:
        response.headers["Retry-After"] = str(retry_after)
        raise HTTPException(
            status_code=429,
            detail=limit_reason,
            headers={"Retry-After": str(retry_after)},
        )

    svc = CodeExecutionService()
    exec_req = ExecutionRequest(
        language=body.language,
        source_code=body.source_code,
        stdin=body.custom_stdin,
        execution_profile=q_cfg["execution_profile"],
        time_limit_sec=q_cfg["time_limit_sec"],
        memory_limit_mb=q_cfg["memory_limit_mb"],
        compiler_flags=q_cfg["compiler_flags"],
    )
    try:
        svc.validate_request(exec_req)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc

    if body.mode == "sample_tests":
        # CRITICAL: Students and run-sample endpoint NEVER execute hidden test cases
        sample_cases = _to_test_specs(q_cfg.get("test_cases") or [], include_hidden=False)
        if not sample_cases:
            raise HTTPException(status_code=400, detail="No public sample test cases configured for this question.")
        suite = await svc.run_test_suite(exec_req, sample_cases)
        db.add(
            CodeExecutionRun(
                assignment_id=aid,
                user_id=user.id,
                attempt_id=active_attempt.id if active_attempt else None,
                question_index=body.question_index,
                language=body.language,
                provider=suite.provider,
                execution_profile=q_cfg["execution_profile"],
                run_mode="sample_tests",
                status=suite.status,
                passed_cases=suite.passed_count,
                total_cases=suite.total_count,
                execution_time_ms=suite.total_time_ms,
                memory_kb=suite.max_memory_kb,
            )
        )
        await db.commit()
        return {"mode": "sample_tests", **suite.model_dump()}

    result = await svc.run_code(exec_req)
    db.add(
        CodeExecutionRun(
            assignment_id=aid,
            user_id=user.id,
            attempt_id=active_attempt.id if active_attempt else None,
            question_index=body.question_index,
            language=body.language,
            provider=result.provider,
            execution_profile=q_cfg["execution_profile"],
            run_mode="custom_run",
            status=result.status,
            passed_cases=1 if result.status == "accepted" else 0,
            total_cases=0,
            execution_time_ms=result.time_ms,
            memory_kb=result.memory_kb,
        )
    )
    await db.commit()
    return {"mode": "custom", **result.model_dump()}


@router.post("/courses/{course_id}/assignments/{aid}/code/verify-solution")
async def verify_assignment_solution(
    course_id: int,
    aid: int,
    body: CodeRunRequest,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    """Professor-only verification running code against ALL public + hidden test cases."""
    try:
        assignment = await AssignmentService(db).verify_assignment_access(aid, user)
        if assignment.course_id != course_id:
            raise PermissionError("Assignment not found in this course.")
        q_cfg = extract_coding_question_config(assignment, body.question_index)
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail=str(exc)) from exc
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc

    all_cases = _to_test_specs(q_cfg.get("test_cases") or [], include_hidden=True)
    if not all_cases:
        raise HTTPException(status_code=400, detail="No test cases configured for this question.")

    svc = CodeExecutionService()
    exec_req = ExecutionRequest(
        language=body.language,
        source_code=body.source_code,
        execution_profile=q_cfg["execution_profile"],
        time_limit_sec=q_cfg["time_limit_sec"],
        memory_limit_mb=q_cfg["memory_limit_mb"],
        compiler_flags=q_cfg["compiler_flags"],
    )
    try:
        suite = await svc.run_test_suite(exec_req, all_cases)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc

    db.add(
        CodeExecutionRun(
            assignment_id=aid,
            user_id=user.id,
            question_index=body.question_index,
            language=body.language,
            provider=suite.provider,
            execution_profile=q_cfg["execution_profile"],
            run_mode="professor_verify",
            status=suite.status,
            passed_cases=suite.passed_count,
            total_cases=suite.total_count,
            execution_time_ms=suite.total_time_ms,
            memory_kb=suite.max_memory_kb,
        )
    )
    await db.commit()
    return {"mode": "professor_verify", **suite.model_dump()}


@router.post("/code/verify-draft")
async def verify_draft_solution(
    body: VerifyDraftRequest,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
):
    """Professor-only draft verifier used inside the Assignment Creation Wizard before publishing."""
    if not body.test_cases:
        raise HTTPException(status_code=400, detail="Add at least one test case before verifying.")

    svc = CodeExecutionService()
    exec_req = ExecutionRequest(
        language=body.language,
        source_code=body.source_code,
        execution_profile=body.execution_profile,
        time_limit_sec=body.time_limit_sec,
        memory_limit_mb=body.memory_limit_mb,
        compiler_flags=body.compiler_flags,
    )
    specs = [
        TestCaseSpec(
            id=tc.id or f"tc_{i + 1}",
            name=tc.name or f"Test Case {i + 1}",
            stdin=tc.stdin,
            expected_output=tc.expected_output,
            weight=tc.weight,
            is_hidden=tc.is_hidden,
            exact_match=tc.exact_match,
        )
        for i, tc in enumerate(body.test_cases)
    ]
    try:
        suite = await svc.run_test_suite(exec_req, specs)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    return {"mode": "professor_verify_draft", **suite.model_dump()}
