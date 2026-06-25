import argparse
import json
from datetime import date, timedelta
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_OUTPUT = ROOT / "data" / "claims-500k.jsonl"

FIRST_NAMES = [
    "Avery",
    "Jordan",
    "Taylor",
    "Morgan",
    "Riley",
    "Casey",
    "Quinn",
    "Jamie",
    "Cameron",
    "Reese",
]
LAST_NAMES = [
    "Johnson",
    "Smith",
    "Lee",
    "Patel",
    "Garcia",
    "Brown",
    "Davis",
    "Wilson",
    "Martinez",
    "Nguyen",
]
PROVIDERS = [
    "Metro Emergency Transport",
    "Northside Dental Group",
    "City Ambulance Services",
    "Regional Medical Center",
    "Summit Orthopedic Clinic",
    "Lakeside Imaging",
    "Valley Physical Therapy",
    "Central Pharmacy",
]
CLAIM_TYPES = ["MEDICAL", "DENTAL", "VISION", "PHARMACY", "BEHAVIORAL"]
STATUSES = ["OPEN", "PENDING", "CLOSED", "DENIED", "IN_REVIEW"]
SERVICE_CODES = [
    "A0430",
    "A0428",
    "A0425",
    "D0120",
    "D1110",
    "99213",
    "99214",
    "97110",
    "J3490",
    "V2020",
]
REASON_CODES = [f"R{i:04d}" for i in range(1, 21)]
DESCRIPTION_TERMS = [
    "ambulance transport",
    "provider billing validation",
    "prior authorization review",
    "medical necessity review",
    "documentation mismatch",
    "member eligibility check",
    "duplicate claim investigation",
    "service code audit",
]


def demo_records():
    return [
        {
            "claimId": "CLM1001",
            "disputeId": "DSP5001",
            "status": "OPEN",
            "claimType": "MEDICAL",
            "memberName": "Avery Johnson",
            "providerName": "Metro Emergency Transport",
            "serviceCodes": ["A0430", "A0428"],
            "reasonCodes": ["R0001", "R0002", "R0003"],
            "createdDate": "2026-06-20",
            "description": "Emergency ambulance transport claim with incomplete prior authorization documentation.",
        },
        {
            "claimId": "CLM1002",
            "disputeId": "DSP5002",
            "status": "PENDING",
            "claimType": "DENTAL",
            "memberName": "Jordan Smith",
            "providerName": "Northside Dental Group",
            "serviceCodes": ["D0120", "D1110"],
            "reasonCodes": ["R0002", "R0004"],
            "createdDate": "2026-06-22",
            "description": "Dental claim pending review because provider billing details require validation.",
        },
        {
            "claimId": "CLM1003",
            "disputeId": "DSP5003",
            "status": "CLOSED",
            "claimType": "MEDICAL",
            "memberName": "Taylor Lee",
            "providerName": "City Ambulance Services",
            "serviceCodes": ["A0430", "A0425"],
            "reasonCodes": ["R0003"],
            "createdDate": "2026-06-24",
            "description": "Closed ambulance mileage claim after documentation review.",
        },
    ]


def build_record(i, start_date, days):
    member = f"{FIRST_NAMES[i % len(FIRST_NAMES)]} {LAST_NAMES[(i // 3) % len(LAST_NAMES)]}"
    service_a = SERVICE_CODES[i % len(SERVICE_CODES)]
    service_b = SERVICE_CODES[(i + 3) % len(SERVICE_CODES)]
    reason_a = REASON_CODES[i % len(REASON_CODES)]
    reason_b = REASON_CODES[(i + 2) % len(REASON_CODES)]
    created = start_date + timedelta(days=(i % days))
    status = STATUSES[i % len(STATUSES)]
    claim_type = CLAIM_TYPES[(i // 5) % len(CLAIM_TYPES)]
    term = DESCRIPTION_TERMS[i % len(DESCRIPTION_TERMS)]

    return {
        "claimId": f"CLM{i:06d}",
        "disputeId": f"DSP{i:07d}",
        "status": status,
        "claimType": claim_type,
        "memberName": member,
        "providerName": PROVIDERS[i % len(PROVIDERS)],
        "serviceCodes": [service_a, service_b],
        "reasonCodes": [reason_a, reason_b] if reason_a != reason_b else [reason_a],
        "createdDate": created.isoformat(),
        "description": f"{claim_type.lower()} claim for {term} with status {status.lower()}.",
    }


def generate(output, count, start_date, end_date):
    output.parent.mkdir(parents=True, exist_ok=True)
    days = (end_date - start_date).days + 1
    if days <= 0:
        raise ValueError("end-date must be on or after start-date")
    if count < 3:
        raise ValueError("count must be at least 3 so demo records are included")

    written = 0
    with output.open("w", encoding="utf-8", newline="\n") as f:
        for record in demo_records():
            f.write(json.dumps(record, separators=(",", ":")) + "\n")
            written += 1

        for i in range(4, count + 1):
            record = build_record(i, start_date, days)
            f.write(json.dumps(record, separators=(",", ":")) + "\n")
            written += 1

    print(f"Wrote {written:,} records to {output}")
    print(f"createdDate range: {start_date.isoformat()} to {end_date.isoformat()}")


def main():
    parser = argparse.ArgumentParser(description="Generate synthetic claims data as JSONL.")
    parser.add_argument("--count", type=int, default=500_000)
    parser.add_argument("--start-date", default="2019-06-25")
    parser.add_argument("--end-date", default="2026-06-24")
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args()

    generate(
        output=args.output,
        count=args.count,
        start_date=date.fromisoformat(args.start_date),
        end_date=date.fromisoformat(args.end_date),
    )


if __name__ == "__main__":
    main()
