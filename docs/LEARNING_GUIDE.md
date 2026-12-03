# LocalCart — Learning Guide

Short explanations of the engineering concepts actually used in this codebase, with pointers to where they live. Read a section before an interview; each one ends with a one-line "say it in an interview" summary.

---

## 1. Modular monolith

One deployable backend, split internally into modules (`backend/src/modules/*`), each owning its routes, validation and service logic. All modules share one PostgreSQL database, which is what lets an order and a stock change commit in **one transaction**. Microservices would need distributed transactions/sagas for the same guarantee.

> *Interview:* "I chose a modular monolith because checkout must atomically touch orders, inventory and payments — one database transaction is simpler and safer than coordinating services."

## 2. Money as integers

`0.1 + 0.2 !== 0.3` in floating point. LocalCart stores every amount as **integer paise** (`₹49.50` → `4950`) and only formats to rupees in the UI.

> *Interview:* "Prices are integer minor units end to end; the client never sends a price, the server computes totals from the database."
