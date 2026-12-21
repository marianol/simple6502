#!/usr/bin/env python3
import argparse
import sys

SECTOR_SIZE = 512

def read_sectors(device, lba, count, out_file=None):
    with open(device, "rb") as f:
        f.seek(lba * SECTOR_SIZE)
        data = f.read(count * SECTOR_SIZE)
    
    if out_file:
        with open(out_file, "wb") as out:
            out.write(data)
        print(f"Saved {len(data)} bytes (LBA {lba}..{lba+count-1}) to {out_file}")
    else:
        for i in range(0, len(data), 16):
            chunk = data[i:i+16]
            hex_str = " ".join(f"{b:02X}" for b in chunk)
            ascii_str = "".join(chr(b) if 32 <= b <= 126 else "." for b in chunk)
            print(f"{(lba * SECTOR_SIZE) + i:08X}  {hex_str:<47}  |{ascii_str}|")

def write_file(device, lba, in_file):
    with open(in_file, "rb") as inp:
        data = inp.read()
    
    rem = len(data) % SECTOR_SIZE
    if rem:
        data += b"\x00" * (SECTOR_SIZE - rem)
        
    with open(device, "r+b") as f:
        f.seek(lba * SECTOR_SIZE)
        f.write(data)
    print(f"Wrote {len(data)} bytes ({len(data)//SECTOR_SIZE} sectors) starting at LBA {lba}")

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="6502 Raw SD Sector Tool")
    parser.add_argument("device", help="Raw disk path (e.g., /dev/rdisk4)")
    sub = parser.add_subparsers(dest="cmd", required=True)

    r = sub.add_parser("read", help="Read sectors")
    r.add_argument("lba", type=int, help="Starting sector (LBA)")
    r.add_argument("-c", "--count", type=int, default=1, help="Number of sectors")
    r.add_argument("-o", "--out", help="Output binary file (prints hex if omitted)")

    w = sub.add_parser("write", help="Write binary file to sectors")
    w.add_argument("lba", type=int, help="Starting sector (LBA)")
    w.add_argument("file", help="Binary file to write")

    args = parser.parse_args()
    if args.cmd == "read":
        read_sectors(args.device, args.lba, args.count, args.out)
    elif args.cmd == "write":
        write_file(args.device, args.lba, args.file)
