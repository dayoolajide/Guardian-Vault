# Guardian Vault Smart Contract

A Clarity smart contract for secure, trustless management of security deposits between property owners (proprietors) and occupants on the Stacks blockchain.

## Overview

Guardian Vault acts as an impartial escrow system that holds funds until both parties agree on distribution terms. It eliminates the need for trust between parties by enforcing rules through code, with built-in dispute resolution handled by a protocol administrator.

## Key Features

- **Dual-consent release**: Funds only move when both parties approve
- **Dispute mechanism**: Either party can raise conflicts for administrator adjudication
- **Flexible distribution**: Supports any percentage split (must total 100%)
- **Protocol fee**: Configurable fee (default 2%, max 10%) on distributions
- **Full audit trail**: All vaults tracked per participant

## Vault Lifecycle

```
┌─────────────┐     ┌─────────────┐     ┌───────────────┐
│  ESTABLISH  │────▶│    LIVE     │────▶│   FINALIZED   │
└─────────────┘     └──────┬──────┘     └───────────────┘
                          │
              ┌───────────┼───────────┐
              ▼           ▼           ▼
        ┌──────────┐ ┌─────────┐ ┌─────────┐
        │ CONTESTED│ │  VOIDED │ │FINALIZED│
        └────┬─────┘ └─────────┘ └─────────┘
             │
             ▼
       ┌───────────┐
       │ FINALIZED │
       └───────────┘
```

## Functions

### Write Functions

| Function | Description | Access |
|----------|-------------|--------|
| `establish-vault` | Create new vault with proprietor, occupant, and deposit amount | Anyone |
| `grant-consent` | Approve the release of funds | Proprietor or Occupant |
| `distribute-holding` | Release funds per agreed split (requires dual consent) | Anyone |
| `raise-conflict` | Flag vault as contested with a reason | Proprietor or Occupant |
| `adjudicate-conflict` | Resolve dispute and distribute funds | Administrator only |
| `void-vault` | Cancel vault and refund occupant (requires dual consent) | Proprietor or Occupant |
| `configure-protocol-cut` | Update the protocol fee percentage | Administrator only |

### Read Functions

| Function | Description |
|----------|-------------|
| `fetch-vault` | Get vault details by ID |
| `fetch-vault-holding` | Get current balance of a vault |
| `fetch-participant-vaults` | List all vault IDs for a participant |
| `calculate-protocol-cut` | Calculate fee for a given amount |
| `fetch-vault-sequence` | Get total number of vaults created |
| `is-vault-administrator` | Check if caller is the administrator |

## Error Codes

| Code | Constant | Meaning |
|------|----------|---------|
| u100 | `err-admin-only` | Action restricted to administrator |
| u101 | `err-vault-missing` | Vault ID does not exist |
| u102 | `err-access-denied` | Caller not authorized for this action |
| u103 | `err-wrong-phase` | Vault is not in the required phase |
| u104 | `err-low-balance` | Insufficient funds in vault |
| u105 | `err-duplicate-vault` | Vault already exists |
| u106 | `err-bad-quantity` | Invalid amount provided |
| u107 | `err-conflict-pending` | Dispute already filed |
| u108 | `err-distribution-failed` | Release validation failed |

## Usage Example

```clarity
;; 1. Occupant establishes vault with 1000 STX deposit
(contract-call? .guardian-vault establish-vault 
  'SP2PROPRIETOR... 
  'SP3OCCUPANT... 
  u1000000000)

;; 2. Both parties consent to release
(contract-call? .guardian-vault grant-consent u1)  ;; Called by proprietor
(contract-call? .guardian-vault grant-consent u1)  ;; Called by occupant

;; 3. Distribute: 20% to proprietor, 80% to occupant
(contract-call? .guardian-vault distribute-holding u1 u20 u80)
```

## Security Considerations

- Only the depositing party transfers STX during vault creation
- Funds are held by the contract until explicit release conditions are met
- Disputes freeze normal operations until administrator resolution
- Protocol fee is capped at 10% maximum
- Each participant can have up to 100 active vaults
