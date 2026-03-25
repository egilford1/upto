import os
from typing import Any, Dict, Optional

from fastapi import FastAPI, Header, HTTPException
from pydantic import BaseModel

from main import run_for_user


app = FastAPI()


class RunRequest(BaseModel):
    userId: str
    label: bool = True
    location: bool = False
    dedup: bool = True


@app.get("/health")
def health() -> Dict[str, Any]:
    return {"ok": True}


@app.post("/run")
def run(req: RunRequest, authorization: Optional[str] = Header(default=None)) -> Dict[str, Any]:
    expected = os.getenv("CLUSTERING_SERVICE_TOKEN", "").strip()
    if expected:
        if not authorization or not authorization.startswith("Bearer "):
            raise HTTPException(status_code=401, detail="missing bearer token")
        token = authorization.replace("Bearer ", "", 1).strip()
        if token != expected:
            raise HTTPException(status_code=403, detail="invalid token")

    # If label/dedup are enabled, OPENAI_API_KEY must be present for the process.
    # Firestore auth uses ADC / service account in Cloud Run.
    run_for_user(
        project_id=os.getenv("GOOGLE_CLOUD_PROJECT"),
        user_id=req.userId,
        limit=2000,
        min_cluster_size=3,
        min_samples=2,
        label_model=("gpt-4o-mini" if req.label else None),
        run_location=req.location,
        run_dedup=req.dedup,
        dry_run=False,
    )

    return {"ok": True}

