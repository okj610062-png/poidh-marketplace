#!/usr/bin/env python3
"""Build Arbitrum create tx: initcode + ABI-encoded address[] constructor arg.
Bisect-safe: emits full 64-char words via format(v,'064x')."""
import json, subprocess, sys, os

ART = "/home/user/poidh-marketplace/out/PoidhNFTMarketplace.sol/PoidhNFTMarketplace.json"
WALLET = json.load(open("/home/user/poidh-wallet.json"))
PK = WALLET["privateKey"]
ADDR = WALLET["address"]
RPC = "https://arbitrum-one-rpc.publicnode.com"

COLLECTIONS = [
    "0xdffe8a4a4103f968ffd61fd082d08c41dcf9b940",  # Arbitrum v1
    "0xddfb1a53e7b73dba09f79fca24765c593d447a80",  # Arbitrum v2
    "0x27e117cc9a8da363442e7bd0618939e3eeeacf6a",  # Arbitrum v3
]

def encode_address_array(addrs_hex):
    # offset word = 32 as FULL 64-hex-char word ("0"*62 + "20")
    off = "0" * 62 + "20"
    ln = "0" * 63 + format(len(addrs_hex), "x")
    assert len(off) == 64 and len(ln) == 64, f"word lens {len(off)},{len(ln)}"
    # strip 0x from inputs — each address must be exactly 40 hex chars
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
assert len(data) % 2 == 0, "odd total hex"
open("/tmp/arb345_calldata.txt", "w").write(data)
print("calldata bytes:", (len(data)) // 2, "(init", len(init)//2, ")")

# dry-run estimate first
r = subprocess.run(["cast", "estimate", "--rpc-url", RPC, "--from", ADDR,
                    "--create", data], capture_output=True, text=True)
print("estimate stdout:", r.stdout.strip())
print("estimate stderr:", r.stderr.strip()[:300])
if not r.stdout.strip().isdigit():
    print("ESTIMATE FAILED — aborting before send")
    sys.exit(1)

est = int(r.stdout.strip())
# Arbitrum: maxPriorityFee = 0, base fee = 0.02 gwei. Use EIP-1559 caps at 1.2x base.
base_wei = 20016000
max_fee = int(base_wei * 1.2)
# gas limit tight: 1.05x estimate (Arb does not waste much; 977k was the 1.2x safety)
gas_limit = int(est * 1.05)
need = gas_limit * max_fee
print("gas_limit:", gas_limit, "| max_fee:", max_fee, "| need:", need)

# balance check
bal = subprocess.run(["cast", "balance", ADDR, "--rpc-url", RPC], capture_output=True, text=True).stdout.strip()
bal = int(bal)
print(f"balance {bal} wei | need {need} wei | {'OK' if bal >= need else 'SHORTFALL ' + str(need - bal) + ' wei'}")
if bal < need:
    sys.exit(2)

# send — explicit EIP-1559 fee caps so cast doesn't guess 2x
argv = ["cast", "send", "--rpc-url", RPC, "--private-key", PK,
        "--gas-limit", str(gas_limit),
        "--gas-price", str(max_fee), "--priority-gas-price", "0",
        "--create", data, "--json"]
r2 = subprocess.run(argv, capture_output=True, text=True)
print("send stdout:", r2.stdout[:800])
print("send stderr:", r2.stderr[:400])
try:
    tx = json.loads(r2.stdout)
    print("status:", tx.get("status"), "| txhash:", tx.get("transactionHash"), "| contract:", tx.get("contractAddress"))
except Exception as e:
    print("parse err:", e)