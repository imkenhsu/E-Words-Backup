#!/usr/bin/env python3

import subprocess
import sys
from pathlib import Path


ROOT = Path("/Users/zefeng/developer/e-word/scripts")
SCRAPE_SCRIPT = ROOT / "qieman_etf_api_scrape.py"
RENDER_SCRIPT = ROOT / "render_qieman_details_md.py"


def run_step(script: Path) -> None:
    result = subprocess.run([sys.executable, str(script)], check=False)
    if result.returncode != 0:
        raise SystemExit(result.returncode)


def main() -> None:
    print("Step 1/2: Fetch latest qieman posts...")
    run_step(SCRAPE_SCRIPT)
    print("Step 2/2: Rebuild markdown and HTML outputs...")
    run_step(RENDER_SCRIPT)
    print("All qieman outputs are up to date.")


if __name__ == "__main__":
    main()
