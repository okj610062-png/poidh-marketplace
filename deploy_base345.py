#!/usr/bin/env python3
"""Base deploy for #345: initcode + ABI-encoded address[] (2 collections)."""
import json, subprocess, sys

ART = "/home/user/poidh-marketplace/out/PoidhNFTMarketplace.sol/PoidhNFTMarketplace.json"
WALLET = json.load(open("/home/user/poidh-wallet.json"))
PK = WALLET["privateKey"]
ADDR = WALLET["address"]
RPC = "https://mainnet.base.org"

COLLECTIONS = [
    "0xddfb1a53e7b73dba09f79fca24765c593d447a80",  # Base v2
    "0x27e117cc9a8da363442e7bd0618939e3eeeacf6a",  # Base v3
]

def encode_address_array(addrs_hex):
    off = "0" * 62 + "20"          # 62 zeros + "20" = 64 chars
    ln = "0" * 62 + format(len(addrs_hex), "x").zfill(2)  # pad to 64 chars
    assert len(off) == 64 and len(ln) == 64
    addrs = [a.lower().removeprefix("0x") for a in addrs_hex]
    assert all(len(a) == 40 for a in addrs), "bad address length"
    body = "".join("0" * 24 + a for a in addrs)  # 24 zeros + 40 hex = 64 chars = 32 bytes
    assert len(body) % 2 == 0
    return off + ln + body

art = json.load(open(ART))
init = art["bytecode"]["object"]
init = init[2:] if init.startswith("0x") else init
enc = encode_address_array(COLLECTIONS)
assert len(enc) % 2 == 0, f"odd encoded args: {len(enc)}"
if len(init) % 2 == 1:
    init = "0" + init
assert len(init) % 2 == 0, "odd initcode hex"

data = "0x" + init + enc
open("/tmp/base345_calldata.txt", "w").write(data)
print("calldata bytes:", (len(data)) // 2)

r = subprocess.run(["cast", "estimate", "--rpc-url", RPC, "--from", ADDR,
                    "--create", data], capture_output=True, text=True)
print("estimate stdout:", r.stdout.strip())
print("estimate stderr:", r.stderr.strip()[:200])
if not r.stdout.strip().isdigit():
    print("ESTIMATE FAILED — aborting before send")
    sys.exit(1)

est = int(r.stdout.strip())
gas_limit = int(est * 1.1)
# Base: 0.006 gwei
max_fee = int(6000000 * 1.5)
need = gas_limit * max_fee
print("gas_limit:", gas_limit, "| max_fee:", max_fee, "| need:", need)

bal = int(subprocess.run(["cast", "balance", ADDR, "--rpc-url", RPC], capture_output=True, text=True).stdout.strip())
print(f"balance {bal} wei | {'OK' if bal >= need else 'SHORTFALL ' + str(need - bal)}")
if bal < need:
    sys.exit(2)

argv = ["cast", "send", "--rpc-url", RPC, "--private-key", PK,
        "--gas-limit", str(gas_limit),
        "--gas-price", str(max_fee), "--priority-gas-price", "0",
        "--create", data, "--json"]
r2 = subprocess.run(argv, capture_output=True, text=True)
print("send stdout:", r2.stdout[:800])
print("send stderr:", r2.stderr[:300])
try:
    tx = json.loads(r2.stdout)
    print("status:", tx.get("status"), "| txhash:", tx.get("transactionHash"), "| contract:", tx.get("contractAddress"))
except Exception as e:
    print("parse err:", e)