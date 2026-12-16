"""Read-only check that the online server has the cloud save and admin tools. Prints counts only."""
import os
import sys
sys.path.insert(0, os.path.dirname(__file__))
from remove_player import call, sql  # noqa: E402

ref = call("GET", "/projects")[0]["id"]
print("saves table:", sql(ref, "select count(*) as n from public.saves")[0]["n"], "saves")
for fn in ["admin_transfer", "finish_restore", "protect_admin_name"]:
    n = sql(ref, f"select count(*) as n from pg_proc where proname = '{fn}'")[0]["n"]
    print(f"{fn}: {'ready' if n else 'MISSING'}")
print("players:", sql(ref, "select count(*) as n from public.players")[0]["n"])
print("Brenden taken:", sql(ref, "select count(*) as n from public.players where lower(username) = 'brenden'")[0]["n"] > 0)
