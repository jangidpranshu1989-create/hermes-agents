"""Download a container image from a registry and unpack it as a plain folder (no root needed).

Usage: fetch_rootfs.py <registry/repo:tag> <dest>. Skips the work when <dest> already has the
same image digest. Handles OCI whiteouts; device nodes are skipped (proot binds /dev).
"""
import json, os, shutil, stat, sys, tarfile, time, urllib.request

ref, dest = sys.argv[1], sys.argv[2]
reg, rest = ref.split("/", 1)
repo, tag = rest.rsplit(":", 1)
ACCEPT = ", ".join([
    "application/vnd.oci.image.index.v1+json", "application/vnd.docker.distribution.manifest.list.v2+json",
    "application/vnd.oci.image.manifest.v1+json", "application/vnd.docker.distribution.manifest.v2+json"])


def get(url, headers=None, tries=5):
    for i in range(tries):
        try:
            return urllib.request.urlopen(urllib.request.Request(url, headers=headers or {}), timeout=120)
        except Exception as e:  # noqa: BLE001
            if i == tries - 1:
                raise
            print(f"retry {url[:80]}: {e}", flush=True)
            time.sleep(3 * (i + 1))


tok = json.load(get(f"https://{reg}/token?scope=repository:{repo}:pull"))["token"]
H = {"Authorization": f"Bearer {tok}", "Accept": ACCEPT}


def manifest(r):
    resp = get(f"https://{reg}/v2/{repo}/manifests/{r}", H)
    return json.load(resp), resp.headers.get("Docker-Content-Digest", r)


m, digest = manifest(tag)
if "manifests" in m:
    pick = [x for x in m["manifests"] if x.get("platform", {}).get("architecture") == "amd64"
            and x.get("platform", {}).get("os") == "linux"][0]
    m, digest = manifest(pick["digest"])

stamp = os.path.join(dest, ".altare-image-digest")
if os.path.exists(stamp) and open(stamp).read().strip() == digest:
    print(f"rootfs already at {digest[:19]}", flush=True)
    sys.exit(0)

tmp = dest + ".new"
shutil.rmtree(tmp, ignore_errors=True)
os.makedirs(tmp)


def rm(p):
    if os.path.islink(p) or os.path.isfile(p):
        os.unlink(p)
    elif os.path.isdir(p):
        shutil.rmtree(p)


def inside(p):
    full = os.path.normpath(os.path.join(tmp, p))
    return full if full.startswith(tmp + os.sep) else None


total = sum(layer["size"] for layer in m["layers"])
print(f"{len(m['layers'])} layers, {total / 1e6:.0f} MB compressed", flush=True)
for n, layer in enumerate(m["layers"], 1):
    t0 = time.time()
    with get(f"https://{reg}/v2/{repo}/blobs/{layer['digest']}", {"Authorization": H["Authorization"]}) as resp, \
            tarfile.open(fileobj=resp, mode="r|*") as tar:
        for mem in tar:
            name = mem.name.lstrip("./")
            if not name:
                continue
            base, leaf = os.path.split(name)
            if leaf == ".wh..wh..opq":
                d = inside(base)
                if d and os.path.isdir(d):
                    for e in os.listdir(d):
                        rm(os.path.join(d, e))
                continue
            if leaf.startswith(".wh."):
                p = inside(os.path.join(base, leaf[4:]))
                if p:
                    rm(p)
                continue
            full = inside(name)
            if not full or mem.ischr() or mem.isblk() or mem.isfifo():
                continue
            if mem.isdir():
                if os.path.lexists(full) and not os.path.isdir(full):
                    rm(full)
                os.makedirs(full, exist_ok=True)
                os.chmod(full, (mem.mode & 0o7777) | 0o700)
                continue
            if os.path.lexists(full):
                rm(full)
            os.makedirs(os.path.dirname(full), exist_ok=True)
            if mem.issym():
                os.symlink(mem.linkname, full)
            elif mem.islnk():
                src = inside(mem.linkname.lstrip("./"))
                if src and os.path.lexists(src):
                    os.link(src, full, follow_symlinks=False)
            else:
                f = tar.extractfile(mem)
                with open(full, "wb") as out:
                    shutil.copyfileobj(f, out, 1 << 20)
                os.chmod(full, (mem.mode & 0o777) | 0o600)
    print(f"layer {n}/{len(m['layers'])} {layer['size'] / 1e6:.0f} MB in {time.time() - t0:.0f}s", flush=True)

with open(os.path.join(tmp, ".altare-image-digest"), "w") as f:
    f.write(digest)
old = dest + ".old"
shutil.rmtree(old, ignore_errors=True)
if os.path.exists(dest):
    os.rename(dest, old)
os.rename(tmp, dest)
shutil.rmtree(old, ignore_errors=True)
print(f"rootfs ready: {digest[:19]}", flush=True)
