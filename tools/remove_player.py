"""Removes one player from the online server, with everything tied to them
(friends, battles, ladder games, trades, gifts, feed posts and reactions), so the name can be used again.
Run from GitHub: Actions > Remove a player > Run workflow, and type the username.
Needs the SUPABASE_ACCESS_TOKEN secret. Only deletes when exactly one player has that name.
"""
import json
import os
import sys
import urllib.request

TOKEN = os.environ.get("SUPABASE_ACCESS_TOKEN", "").strip()
API = "https://api.supabase.com/v1"


def call(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(API + path, data=data, method=method, headers={
        "Authorization": "Bearer " + TOKEN, "Content-Type": "application/json",
        "User-Agent": "SlabRoller-admin/1.0"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.loads(r.read().decode() or "null")


def sql(ref, query):
    return call("POST", f"/projects/{ref}/database/query", {"query": query})


def main(username):
    username = username.strip()
    if not TOKEN:
        sys.exit("No SUPABASE_ACCESS_TOKEN secret.")
    if not (2 <= len(username) <= 20):
        sys.exit("Usernames are 2 to 20 characters.")
    literal = "'" + username.replace("'", "''") + "'"
    ref = call("GET", "/projects")[0]["id"]

    found = sql(ref, f"""
        select p.id, p.username, p.packs_opened,
          (select count(*) from public.friends f where f.player_id = p.id or f.friend_id = p.id) as friend_links
        from public.players p where lower(p.username) = lower({literal})""")
    if len(found) != 1:
        sys.exit(f"Found {len(found)} players named '{username}', so nothing was removed.")
    p = found[0]
    print(f"Found '{p['username']}': {p['packs_opened']} packs opened, {p['friend_links']} friend links")

    # removing the sign-in removes the player and everything tied to it (the tables cascade)
    sql(ref, f"delete from auth.users where id = '{p['id']}'")
    sql(ref, f"delete from public.players where id = '{p['id']}'")
    left = sql(ref, f"select count(*) as n from public.players where lower(username) = lower({literal})")
    if left and left[0]["n"] == 0:
        print(f"Removed '{p['username']}'. The name is free again.")
    else:
        sys.exit("Something went wrong: the player is still there.")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "")
