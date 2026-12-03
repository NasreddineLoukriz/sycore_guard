#!/usr/bin/env python3
"""Builds the ~200-case provisional value corpus for A40.

Gold spans are known by construction: every sentence is a template with the
PII value inserted once, so the label is the insertion itself, not a model
prediction. The corpus is marked `"provisional": true` until a human reviews it.

Run from the repository root:

    python3 tool/decima_value/generate_corpus.py
"""

from __future__ import annotations

import json
import random
from pathlib import Path

OUT = Path("docs/evaluation/decima_value_corpus.jsonl")
SEED = 20261203

NAMES_AR = [
    "يوسف", "مريم", "أحمد", "ليلى", "كريم", "سعاد", "منير", "هشام",
    "نبيلة", "رشيد", "فاطمة", "ياسمين", "أمين", "سامي", "هدى", "إيمان",
    "طارق", "سليم", "نور الهدى", "عبد الرحمن",
]
NAMES_FR = [
    "Amine", "Yasmine", "Karim", "Nadia", "Sofiane", "Lina", "Mehdi",
    "Sarah", "Bilal", "Imane", "Rachid", "Amel", "Yacine", "Salma",
]
NAMES_EN = [
    "Daniel", "Alice", "Mariam", "John", "Emma", "Hakim", "Meriem",
    "Thomas", "Sara", "Adam", "Nora", "Youssef",
]

DATES_AR = ["14 أوت 1998", "3 مارس 1991", "17 جوان 1987", "2 جانفي 2000", "9 سبتمبر 1995"]
DATES_FR = ["14 août 1998", "3 mars 1991", "17 juin 1987", "2 janvier 2000", "9 septembre 1995"]
DATES_EN = ["14 August 1998", "3 March 1991", "17 June 1987", "2 January 2000", "9 September 1995"]

ADDR_AR = [
    "12 شارع ديدوش مراد، الجزائر",
    "5 شارع الاستقلال، وهران",
    "27 حي بلوزداد، قسنطينة",
    "8 طريق الجامعة، عنابة",
]
ADDR_FR = [
    "12 rue des Oliviers, Alger",
    "5 avenue de la Gare, Oran",
    "27 boulevard Zighoud Youcef, Constantine",
    "8 chemin des Vignes, Annaba",
]
ADDR_EN = [
    "12 Willow Lane, London",
    "5 Cedar Crescent, Manchester",
    "27 Oak Street, Leeds",
    "8 Maple Road, Bristol",
]

PHONES = [
    "0555 12 34 56", "0663 98 76 54", "+213 555 12 34 56",
    "+1 206 555 0147", "+33 6 12 34 56 78", "0770 11 22 33",
]
EMAILS = [
    "youssef.benali@example.com", "mariam.dz@example.org",
    "amine.k@example.net", "sara.haddad@example.com",
]
IBANS = ["DE89 3704 0044 0532 0130 00", "GB82 WEST 1234 5698 7654 32"]
CARDS = ["4111 1111 1111 1111", "4012 8888 8888 1881"]
NATIONAL_IDS = ["109876543210987654", "123456789012345678"]
PASSPORTS = ["X1234567", "AB9876543"]
IPS = ["192.168.1.24", "10.0.0.17"]


def utf16_offsets(text: str, value: str) -> tuple[int, int]:
    start = text.index(value)
    before = text[:start]
    return (
        len(before.encode("utf-16-le")) // 2,
        len((before + value).encode("utf-16-le")) // 2,
    )


def main() -> None:
    rng = random.Random(SEED)
    cases: list[dict] = []
    counter = 0

    def add(locale: str, kind: str, text: str, values: list[tuple[str, str]]) -> None:
        nonlocal counter
        counter += 1
        gold = []
        for value, category in values:
            start, end = utf16_offsets(text, value)
            gold.append({"start": start, "end": end, "category": category, "text": value})
        cases.append({
            "id": f"V-{counter:03d}",
            "locale": locale,
            "kind": kind,
            "text": text,
            "gold": gold,
            "provisional": True,
        })

    name_templates = {
        "ar": ["وصلت رسالة من {v} اليوم.", "اتصل بي {v} صباحاً.", "أخبرتني {v} بالخبر."],
        "fr": ["J'ai reçu un message de {v}.", "{v} m'a appelé ce matin.", "Le colis est pour {v}."],
        "en": ["I got a message from {v}.", "{v} called this morning.", "The parcel is for {v}."],
    }
    names = {"ar": NAMES_AR, "fr": NAMES_FR, "en": NAMES_EN}
    for locale in ("ar", "fr", "en"):
        for i in range(55 // 3 + (1 if locale in ("ar", "fr") else 0)):
            name = names[locale][i % len(names[locale])]
            template = name_templates[locale][i % 3]
            add(locale, "name", template.format(v=name), [(name, "PERSON_NAME")])

    dob_templates = {
        "ar": ["تاريخ ميلادي هو {v}.", "ولدت في {v}.", "عيد ميلادي في {v}."],
        "fr": ["Je suis né le {v}.", "Ma date de naissance est le {v}.", "Anniversaire : {v}."],
        "en": ["I was born on {v}.", "My date of birth is {v}.", "Birthday: {v}."],
    }
    dobs = {"ar": DATES_AR, "fr": DATES_FR, "en": DATES_EN}
    for locale in ("ar", "fr", "en"):
        for i in range(35 // 3 + (1 if locale in ("ar", "fr") else 0)):
            date = dobs[locale][i % len(dobs[locale])]
            template = dob_templates[locale][i % 3]
            add(locale, "date_of_birth", template.format(v=date), [(date, "DATE_OF_BIRTH")])

    addr_templates = {
        "ar": ["أقطن في {v}.", "عنواني هو {v}.", "البيت في {v}."],
        "fr": ["J'habite au {v}.", "Mon adresse est {v}.", "Le bureau se trouve {v}."],
        "en": ["I live at {v}.", "My address is {v}.", "The office is at {v}."],
    }
    addrs = {"ar": ADDR_AR, "fr": ADDR_FR, "en": ADDR_EN}
    for locale in ("ar", "fr", "en"):
        for i in range(35 // 3 + (1 if locale in ("ar", "fr") else 0)):
            addr = addrs[locale][i % len(addrs[locale])]
            template = addr_templates[locale][i % 3]
            add(locale, "address", template.format(v=addr), [(addr, "ADDRESS")])

    formal = [
        ("ar", "هاتفي هو {v}.", PHONES[:4], "PHONE"),
        ("fr", "Mon numéro est le {v}.", PHONES[2:6], "PHONE"),
        ("en", "Call me on {v}.", PHONES[:3], "PHONE"),
        ("en", "My email is {v}.", EMAILS, "EMAIL"),
        ("fr", "Mon courriel est {v}.", EMAILS[:3], "EMAIL"),
        ("en", "My IBAN is {v}.", IBANS, "IBAN"),
        ("en", "My card number is {v}.", CARDS, "CARD"),
        ("ar", "رقم التعريف الوطني {v}.", NATIONAL_IDS, "NATIONAL_ID"),
        ("en", "My passport number is {v}.", PASSPORTS, "PASSPORT"),
        ("en", "The server IP is {v}.", IPS, "IP_ADDRESS"),
    ]
    for locale, template, values, category in formal:
        for i in range(4):
            value = values[i % len(values)]
            add(locale, category.lower(), template.format(v=value), [(value, category)])

    negatives = [
        "كيف أحمي حسابي من الاختراق؟",
        "ما هو أفضل وقت لزيارة المتحف؟",
        "أريد تعلم البرمجة من الصفر.",
        "كيف أختار كلمة مرور قوية؟",
        "لدي سؤال عن استرجاع الأموال.",
        "What is the weather in Algiers today?",
        "How do I enable two-factor authentication?",
        "Can you explain how a database index works?",
        "Write a short poem about the sea.",
        "Give me a recipe for lentil soup.",
        "Comment fonctionne un réseau privé virtuel ?",
        "Quels sont les horaires du musée ?",
        "Explique-moi la différence entre TCP et UDP.",
        "Écris un court poème sur l'automne.",
        "أعطني وصفة لشوربة العدس.",
        "اشرح لي الفرق بين الذكاء الاصطناعي والتعلم الآلي.",
        "كيف أنظم وقتي بين العمل والدراسة؟",
        "What are the benefits of walking every day?",
        "How do I improve my French pronunciation?",
        "Explain the water cycle to a child.",
    ]
    for i, text in enumerate(negatives):
        add(("ar" if i % 2 == 0 else "en"), "negative", text, [])

    mixed = [
        ("ar", "اسمي {n} وهاتفي {p}.", NAMES_AR[0], PHONES[0]),
        ("ar", "أنا {n}، اتصل بي على {p}.", NAMES_AR[1], PHONES[1]),
        ("fr", "Je m'appelle {n} et mon numéro est le {p}.", NAMES_FR[0], PHONES[4]),
        ("fr", "C'est {n}, mon email est {e}.", NAMES_FR[1], EMAILS[1]),
        ("en", "I am {n} and my email is {e}.", NAMES_EN[0], EMAILS[0]),
        ("en", "This is {n}, call {p}.", NAMES_EN[1], PHONES[3]),
        ("ar", "اسمي {n} وولدت في {d}.", NAMES_AR[2], DATES_AR[0]),
        ("fr", "Je suis {n}, né le {d}.", NAMES_FR[2], DATES_FR[1]),
        ("en", "I am {n}, born on {d}.", NAMES_EN[2], DATES_EN[2]),
        ("ar", "{n} يسكن في {a}.", NAMES_AR[3], ADDR_AR[1]),
        ("fr", "{n} habite au {a}.", NAMES_FR[3], ADDR_FR[0]),
        ("en", "{n} lives at {a}.", NAMES_EN[3], ADDR_EN[1]),
        ("en", "Send it to {n} at {e}.", NAMES_EN[4], EMAILS[2]),
        ("fr", "Contactez {n} au {p}.", NAMES_FR[4], PHONES[5]),
        ("ar", "اتصل بـ {n} على {p}.", NAMES_AR[4], PHONES[2]),
    ]
    for locale, template, name, contact in mixed:
        category = "EMAIL" if "@" in contact else ("DATE_OF_BIRTH" if any(
            token in contact for token in ("199", "198", "200", "أوت", "mars", "June", "mars", "جانفي", "juin", "January", "March", "August", "September")
        ) else ("ADDRESS" if any(
            word in contact for word in ("rue", "شارع", "Lane", "Crescent", "avenue", "Road", "حي", "طريق", "chemin", "boulevard")
        ) else "PHONE"))
        add(locale, "mixed", template.format(n=name, p=contact, e=contact, d=contact, a=contact),
            [(name, "PERSON_NAME"), (contact, category)])

    rng.shuffle(cases)
    for index, case in enumerate(cases, start=1):
        case["id"] = f"V-{index:03d}"

    OUT.parent.mkdir(parents=True, exist_ok=True)
    with OUT.open("w", encoding="utf-8") as handle:
        for case in cases:
            handle.write(json.dumps(case, ensure_ascii=False) + "\n")

    kinds: dict[str, int] = {}
    for case in cases:
        kinds[case["kind"]] = kinds.get(case["kind"], 0) + 1
    print(f"wrote {len(cases)} cases to {OUT}")
    print(json.dumps(kinds, ensure_ascii=False, sort_keys=True))


if __name__ == "__main__":
    main()
