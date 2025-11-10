;; Medical Malpractice Claims Coordinator Contract
;; Manages incident reporting, claims investigation, settlement negotiations, and provider risk assessment

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-invalid-status (err u105))
(define-constant err-settlement-pending (err u106))
(define-constant err-not-investigator (err u107))
(define-constant err-claim-closed (err u108))

;; Claim Status Constants
(define-constant status-filed u1)
(define-constant status-under-investigation u2)
(define-constant status-in-negotiation u3)
(define-constant status-settled u4)
(define-constant status-dismissed u5)
(define-constant status-litigation u6)

;; Severity Levels
(define-constant severity-minor u1)
(define-constant severity-moderate u2)
(define-constant severity-serious u3)
(define-constant severity-critical u4)
(define-constant severity-catastrophic u5)

;; Data Variables
(define-data-var incident-id-nonce uint u0)
(define-data-var claim-id-nonce uint u0)
(define-data-var investigation-id-nonce uint u0)
(define-data-var settlement-id-nonce uint u0)

;; Data Maps

;; Incident Reports
(define-map incidents
  { incident-id: uint }
  {
    reporter: principal,
    incident-type: (string-ascii 100),
    severity: uint,
    description: (string-utf8 500),
    reported-at: uint,
    verified: bool
  }
)

;; Malpractice Claims
(define-map claims
  { claim-id: uint }
  {
    incident-id: uint,
    claimant: principal,
    provider: principal,
    filed-at: uint,
    claim-amount: uint,
    description: (string-utf8 500),
    status: uint,
    closed: bool
  }
)

;; Provider Risk Profiles
(define-map provider-profiles
  { provider: principal }
  {
    total-incidents: uint,
    total-claims: uint,
    settled-claims: uint,
    dismissed-claims: uint,
    total-settlements: uint,
    risk-score: uint,
    last-updated: uint
  }
)

;; Investigations
(define-map investigations
  { investigation-id: uint }
  {
    claim-id: uint,
    investigator: principal,
    assigned-at: uint,
    completed: bool,
    findings: (string-utf8 1000),
    recommendation: (string-ascii 200),
    completed-at: uint
  }
)

;; Settlement Offers
(define-map settlements
  { settlement-id: uint }
  {
    claim-id: uint,
    proposed-by: principal,
    settlement-amount: uint,
    proposed-at: uint,
    accepted: bool,
    rejected: bool,
    counter-offer: uint,
    finalized: bool
  }
)

;; Legal Defense Assignments
(define-map legal-defense
  { claim-id: uint }
  {
    attorney: principal,
    assigned-at: uint,
    defense-strategy: (string-utf8 500),
    estimated-cost: uint,
    actual-cost: uint
  }
)

;; Claim to Investigation mapping
(define-map claim-investigations
  { claim-id: uint }
  { investigation-id: uint }
)

;; Read-only functions

(define-read-only (get-incident (incident-id uint))
  (map-get? incidents { incident-id: incident-id })
)

(define-read-only (get-claim (claim-id uint))
  (map-get? claims { claim-id: claim-id })
)

(define-read-only (get-provider-profile (provider principal))
  (map-get? provider-profiles { provider: provider })
)

(define-read-only (get-investigation (investigation-id uint))
  (map-get? investigations { investigation-id: investigation-id })
)

(define-read-only (get-settlement (settlement-id uint))
  (map-get? settlements { settlement-id: settlement-id })
)

(define-read-only (get-legal-defense (claim-id uint))
  (map-get? legal-defense { claim-id: claim-id })
)

(define-read-only (get-claim-investigation (claim-id uint))
  (map-get? claim-investigations { claim-id: claim-id })
)

(define-read-only (calculate-risk-score (provider principal))
  (match (get-provider-profile provider)
    profile
      (let
        (
          (claims-ratio (if (> (get total-incidents profile) u0)
                          (/ (* (get total-claims profile) u100) (get total-incidents profile))
                          u0))
          (settlement-ratio (if (> (get total-claims profile) u0)
                              (/ (* (get settled-claims profile) u100) (get total-claims profile))
                              u0))
        )
        (+ claims-ratio settlement-ratio)
      )
    u0
  )
)

;; Public functions

;; Report an incident
(define-public (report-incident (incident-type (string-ascii 100)) (severity uint) (description (string-utf8 500)))
  (let
    (
      (new-incident-id (+ (var-get incident-id-nonce) u1))
      (caller tx-sender)
    )
    ;; Validate severity
    (asserts! (and (>= severity severity-minor) (<= severity severity-catastrophic)) err-invalid-input)
    
    ;; Create incident record
    (map-set incidents
      { incident-id: new-incident-id }
      {
        reporter: caller,
        incident-type: incident-type,
        severity: severity,
        description: description,
        reported-at: stacks-block-height,
        verified: false
      }
    )
    
    ;; Increment nonce
    (var-set incident-id-nonce new-incident-id)
    
    (ok new-incident-id)
  )
)

;; Verify an incident (contract owner only)
(define-public (verify-incident (incident-id uint))
  (let
    (
      (incident-data (unwrap! (get-incident incident-id) err-not-found))
    )
    ;; Only contract owner can verify
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    ;; Update incident verification
    (map-set incidents
      { incident-id: incident-id }
      (merge incident-data { verified: true })
    )
    
    (ok true)
  )
)

;; File a claim
(define-public (file-claim (incident-id uint) (provider principal) (claim-amount uint) (description (string-utf8 500)))
  (let
    (
      (new-claim-id (+ (var-get claim-id-nonce) u1))
      (caller tx-sender)
      (incident-data (unwrap! (get-incident incident-id) err-not-found))
    )
    ;; Verify incident exists and is verified
    (asserts! (get verified incident-data) err-invalid-status)
    
    ;; Create claim record
    (map-set claims
      { claim-id: new-claim-id }
      {
        incident-id: incident-id,
        claimant: caller,
        provider: provider,
        filed-at: stacks-block-height,
        claim-amount: claim-amount,
        description: description,
        status: status-filed,
        closed: false
      }
    )
    
    ;; Update provider profile
    (match (get-provider-profile provider)
      existing-profile
        (map-set provider-profiles
          { provider: provider }
          (merge existing-profile
            {
              total-claims: (+ (get total-claims existing-profile) u1),
              last-updated: stacks-block-height
            }
          )
        )
      ;; Create new profile if doesn't exist
      (map-set provider-profiles
        { provider: provider }
        {
          total-incidents: u1,
          total-claims: u1,
          settled-claims: u0,
          dismissed-claims: u0,
          total-settlements: u0,
          risk-score: u0,
          last-updated: stacks-block-height
        }
      )
    )
    
    ;; Increment nonce
    (var-set claim-id-nonce new-claim-id)
    
    (ok new-claim-id)
  )
)

;; Assign investigator to claim
(define-public (assign-investigator (claim-id uint) (investigator principal))
  (let
    (
      (new-investigation-id (+ (var-get investigation-id-nonce) u1))
      (claim-data (unwrap! (get-claim claim-id) err-not-found))
    )
    ;; Only contract owner can assign investigators
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    ;; Verify claim is not closed
    (asserts! (not (get closed claim-data)) err-claim-closed)
    
    ;; Create investigation record
    (map-set investigations
      { investigation-id: new-investigation-id }
      {
        claim-id: claim-id,
        investigator: investigator,
        assigned-at: stacks-block-height,
        completed: false,
        findings: u"",
        recommendation: "",
        completed-at: u0
      }
    )
    
    ;; Map claim to investigation
    (map-set claim-investigations
      { claim-id: claim-id }
      { investigation-id: new-investigation-id }
    )
    
    ;; Update claim status
    (map-set claims
      { claim-id: claim-id }
      (merge claim-data { status: status-under-investigation })
    )
    
    ;; Increment nonce
    (var-set investigation-id-nonce new-investigation-id)
    
    (ok new-investigation-id)
  )
)

;; Submit investigation findings
(define-public (submit-findings (investigation-id uint) (findings (string-utf8 1000)) (recommendation (string-ascii 200)))
  (let
    (
      (investigation-data (unwrap! (get-investigation investigation-id) err-not-found))
      (claim-data (unwrap! (get-claim (get claim-id investigation-data)) err-not-found))
    )
    ;; Only assigned investigator can submit findings
    (asserts! (is-eq tx-sender (get investigator investigation-data)) err-not-investigator)
    
    ;; Update investigation record
    (map-set investigations
      { investigation-id: investigation-id }
      (merge investigation-data
        {
          completed: true,
          findings: findings,
          recommendation: recommendation,
          completed-at: stacks-block-height
        }
      )
    )
    
    ;; Update claim status to negotiation
    (map-set claims
      { claim-id: (get claim-id investigation-data) }
      (merge claim-data { status: status-in-negotiation })
    )
    
    (ok true)
  )
)

;; Propose settlement
(define-public (propose-settlement (claim-id uint) (settlement-amount uint))
  (let
    (
      (new-settlement-id (+ (var-get settlement-id-nonce) u1))
      (caller tx-sender)
      (claim-data (unwrap! (get-claim claim-id) err-not-found))
    )
    ;; Verify claim is in valid status for settlement
    (asserts!
      (or
        (is-eq (get status claim-data) status-in-negotiation)
        (is-eq (get status claim-data) status-litigation)
      )
      err-invalid-status
    )
    
    ;; Verify caller is claimant or provider
    (asserts!
      (or
        (is-eq caller (get claimant claim-data))
        (is-eq caller (get provider claim-data))
      )
      err-unauthorized
    )
    
    ;; Create settlement offer
    (map-set settlements
      { settlement-id: new-settlement-id }
      {
        claim-id: claim-id,
        proposed-by: caller,
        settlement-amount: settlement-amount,
        proposed-at: stacks-block-height,
        accepted: false,
        rejected: false,
        counter-offer: u0,
        finalized: false
      }
    )
    
    ;; Increment nonce
    (var-set settlement-id-nonce new-settlement-id)
    
    (ok new-settlement-id)
  )
)

;; Accept settlement
(define-public (accept-settlement (settlement-id uint))
  (let
    (
      (settlement-data (unwrap! (get-settlement settlement-id) err-not-found))
      (claim-data (unwrap! (get-claim (get claim-id settlement-data)) err-not-found))
      (caller tx-sender)
    )
    ;; Verify caller is opposite party from proposer
    (asserts!
      (or
        (and (is-eq (get proposed-by settlement-data) (get claimant claim-data))
             (is-eq caller (get provider claim-data)))
        (and (is-eq (get proposed-by settlement-data) (get provider claim-data))
             (is-eq caller (get claimant claim-data)))
      )
      err-unauthorized
    )
    
    ;; Update settlement as accepted
    (map-set settlements
      { settlement-id: settlement-id }
      (merge settlement-data { accepted: true, finalized: true })
    )
    
    ;; Update claim status to settled
    (map-set claims
      { claim-id: (get claim-id settlement-data) }
      (merge claim-data { status: status-settled, closed: true })
    )
    
    ;; Update provider profile
    (match (get-provider-profile (get provider claim-data))
      profile
        (let
          (
            (new-settled-claims (+ (get settled-claims profile) u1))
            (new-total-settlements (+ (get total-settlements profile) (get settlement-amount settlement-data)))
          )
          (map-set provider-profiles
            { provider: (get provider claim-data) }
            (merge profile
              {
                settled-claims: new-settled-claims,
                total-settlements: new-total-settlements,
                risk-score: (calculate-risk-score (get provider claim-data)),
                last-updated: stacks-block-height
              }
            )
          )
        )
      true
    )
    
    (ok true)
  )
)

;; Reject settlement and counter-offer
(define-public (reject-settlement (settlement-id uint) (counter-offer-amount uint))
  (let
    (
      (settlement-data (unwrap! (get-settlement settlement-id) err-not-found))
      (claim-data (unwrap! (get-claim (get claim-id settlement-data)) err-not-found))
      (caller tx-sender)
    )
    ;; Verify caller is opposite party from proposer
    (asserts!
      (or
        (and (is-eq (get proposed-by settlement-data) (get claimant claim-data))
             (is-eq caller (get provider claim-data)))
        (and (is-eq (get proposed-by settlement-data) (get provider claim-data))
             (is-eq caller (get claimant claim-data)))
      )
      err-unauthorized
    )
    
    ;; Update settlement as rejected with counter-offer
    (map-set settlements
      { settlement-id: settlement-id }
      (merge settlement-data
        {
          rejected: true,
          counter-offer: counter-offer-amount
        }
      )
    )
    
    (ok true)
  )
)

;; Assign legal defense
(define-public (assign-legal-defense (claim-id uint) (attorney principal) (defense-strategy (string-utf8 500)) (estimated-cost uint))
  (let
    (
      (claim-data (unwrap! (get-claim claim-id) err-not-found))
    )
    ;; Verify caller is provider or contract owner
    (asserts!
      (or
        (is-eq tx-sender (get provider claim-data))
        (is-eq tx-sender contract-owner)
      )
      err-unauthorized
    )
    
    ;; Create legal defense assignment
    (map-set legal-defense
      { claim-id: claim-id }
      {
        attorney: attorney,
        assigned-at: stacks-block-height,
        defense-strategy: defense-strategy,
        estimated-cost: estimated-cost,
        actual-cost: u0
      }
    )
    
    ;; Update claim status to litigation if not already
    (if (is-eq (get status claim-data) status-in-negotiation)
      (map-set claims
        { claim-id: claim-id }
        (merge claim-data { status: status-litigation })
      )
      true
    )
    
    (ok true)
  )
)

;; Dismiss claim (contract owner only)
(define-public (dismiss-claim (claim-id uint) (reason (string-utf8 500)))
  (let
    (
      (claim-data (unwrap! (get-claim claim-id) err-not-found))
    )
    ;; Only contract owner can dismiss
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    ;; Update claim as dismissed
    (map-set claims
      { claim-id: claim-id }
      (merge claim-data { status: status-dismissed, closed: true })
    )
    
    ;; Update provider profile
    (match (get-provider-profile (get provider claim-data))
      profile
        (map-set provider-profiles
          { provider: (get provider claim-data) }
          (merge profile
            {
              dismissed-claims: (+ (get dismissed-claims profile) u1),
              last-updated: stacks-block-height
            }
          )
        )
      true
    )
    
    (ok true)
  )
)

;; Update legal defense costs
(define-public (update-legal-costs (claim-id uint) (actual-cost uint))
  (let
    (
      (defense-data (unwrap! (get-legal-defense claim-id) err-not-found))
      (claim-data (unwrap! (get-claim claim-id) err-not-found))
    )
    ;; Verify caller is attorney or contract owner
    (asserts!
      (or
        (is-eq tx-sender (get attorney defense-data))
        (is-eq tx-sender contract-owner)
      )
      err-unauthorized
    )
    
    ;; Update actual cost
    (map-set legal-defense
      { claim-id: claim-id }
      (merge defense-data { actual-cost: actual-cost })
    )
    
    (ok true)
  )
)

;; title: malpractice-claims-coordinator
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

