#!/usr/bin/env python3
"""Tiny CLI that greets and prints today's date."""

from datetime import date


def main() -> None:
    print("Hello from Cursor Agent!")
    print(f"Today's date: {date.today().isoformat()}")


if __name__ == "__main__":
    main()
