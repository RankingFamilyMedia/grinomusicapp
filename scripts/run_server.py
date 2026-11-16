from pathlib import Path
import os
import sys
root=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root))
# Load local .env without evaluating shell code.
env_file=root/'.env'
if env_file.exists():
    for line in env_file.read_text().splitlines():
        line=line.strip()
        if line and not line.startswith('#') and '=' in line:
            k,v=line.split('=',1); os.environ.setdefault(k.strip(),v.strip().strip('"').strip("'"))
import uvicorn
if __name__=='__main__': uvicorn.run('server.app:app',host=os.getenv('HOST','127.0.0.1'),port=int(os.getenv('PORT','8000')))
