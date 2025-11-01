;; property-registry
;; Registers properties with legal documentation and ownership records,
;; tokenizes properties into fractional shares, maintains property metadata
;; and valuation data, and handles compliance with real estate regulations.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-insufficient-shares (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-unauthorized (err u105))
(define-constant err-property-inactive (err u106))
(define-constant err-invalid-valuation (err u107))

;; Data Variables
(define-data-var property-nonce uint u0)

;; Data Maps
(define-map properties
  { property-id: uint }
  {
    owner: principal,
    address: (string-ascii 256),
    legal-doc-hash: (string-ascii 64),
    total-shares: uint,
    available-shares: uint,
    price-per-share: uint,
    valuation: uint,
    is-active: bool,
    created-at: uint,
    updated-at: uint
  }
)

(define-map property-shares
  { property-id: uint, holder: principal }
  { shares: uint }
)

(define-map property-metadata
  { property-id: uint }
  {
    property-type: (string-ascii 64),
    square-footage: uint,
    bedrooms: uint,
    bathrooms: uint,
    year-built: uint,
    additional-info: (string-ascii 512)
  }
)

(define-map compliance-records
  { property-id: uint }
  {
    jurisdiction: (string-ascii 64),
    compliance-status: (string-ascii 32),
    last-audit-date: uint,
    next-audit-date: uint,
    regulatory-notes: (string-ascii 256)
  }
)

;; Read-Only Functions
(define-read-only (get-property (property-id uint))
  (map-get? properties { property-id: property-id })
)

(define-read-only (get-property-shares (property-id uint) (holder principal))
  (default-to 
    { shares: u0 }
    (map-get? property-shares { property-id: property-id, holder: holder })
  )
)

(define-read-only (get-property-metadata (property-id uint))
  (map-get? property-metadata { property-id: property-id })
)

(define-read-only (get-compliance-record (property-id uint))
  (map-get? compliance-records { property-id: property-id })
)

(define-read-only (get-property-nonce)
  (var-get property-nonce)
)

(define-read-only (calculate-share-value (property-id uint) (shares uint))
  (match (get-property property-id)
    property (ok (* (get price-per-share property) shares))
    err-not-found
  )
)

;; Public Functions
(define-public (register-property 
  (address (string-ascii 256))
  (legal-doc-hash (string-ascii 64))
  (total-shares uint)
  (price-per-share uint)
  (valuation uint)
)
  (let
    (
      (property-id (+ (var-get property-nonce) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> total-shares u0) err-invalid-amount)
    (asserts! (> price-per-share u0) err-invalid-amount)
    (asserts! (> valuation u0) err-invalid-valuation)
    
    (map-set properties
      { property-id: property-id }
      {
        owner: tx-sender,
        address: address,
        legal-doc-hash: legal-doc-hash,
        total-shares: total-shares,
        available-shares: total-shares,
        price-per-share: price-per-share,
        valuation: valuation,
        is-active: true,
        created-at: stacks-block-height,
        updated-at: stacks-block-height
      }
    )
    
    (var-set property-nonce property-id)
    (ok property-id)
  )
)

(define-public (add-property-metadata
  (property-id uint)
  (property-type (string-ascii 64))
  (square-footage uint)
  (bedrooms uint)
  (bathrooms uint)
  (year-built uint)
  (additional-info (string-ascii 512))
)
  (let
    (
      (property (unwrap! (get-property property-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner property)) err-unauthorized)
    
    (map-set property-metadata
      { property-id: property-id }
      {
        property-type: property-type,
        square-footage: square-footage,
        bedrooms: bedrooms,
        bathrooms: bathrooms,
        year-built: year-built,
        additional-info: additional-info
      }
    )
    (ok true)
  )
)

(define-public (purchase-shares (property-id uint) (shares uint))
  (let
    (
      (property (unwrap! (get-property property-id) err-not-found))
      (current-shares (get shares (get-property-shares property-id tx-sender)))
      (total-cost (* shares (get price-per-share property)))
    )
    (asserts! (get is-active property) err-property-inactive)
    (asserts! (> shares u0) err-invalid-amount)
    (asserts! (>= (get available-shares property) shares) err-insufficient-shares)
    
    ;; Update property available shares
    (map-set properties
      { property-id: property-id }
      (merge property { 
        available-shares: (- (get available-shares property) shares),
        updated-at: stacks-block-height
      })
    )
    
    ;; Update holder shares
    (map-set property-shares
      { property-id: property-id, holder: tx-sender }
      { shares: (+ current-shares shares) }
    )
    
    (ok true)
  )
)

(define-public (transfer-shares 
  (property-id uint) 
  (recipient principal) 
  (shares uint)
)
  (let
    (
      (property (unwrap! (get-property property-id) err-not-found))
      (sender-shares (get shares (get-property-shares property-id tx-sender)))
      (recipient-shares (get shares (get-property-shares property-id recipient)))
    )
    (asserts! (get is-active property) err-property-inactive)
    (asserts! (> shares u0) err-invalid-amount)
    (asserts! (>= sender-shares shares) err-insufficient-shares)
    
    ;; Update sender shares
    (map-set property-shares
      { property-id: property-id, holder: tx-sender }
      { shares: (- sender-shares shares) }
    )
    
    ;; Update recipient shares
    (map-set property-shares
      { property-id: property-id, holder: recipient }
      { shares: (+ recipient-shares shares) }
    )
    
    (ok true)
  )
)

(define-public (update-property-valuation (property-id uint) (new-valuation uint))
  (let
    (
      (property (unwrap! (get-property property-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner property)) err-unauthorized)
    (asserts! (> new-valuation u0) err-invalid-valuation)
    
    (map-set properties
      { property-id: property-id }
      (merge property { 
        valuation: new-valuation,
        updated-at: stacks-block-height
      })
    )
    (ok true)
  )
)

(define-public (update-share-price (property-id uint) (new-price uint))
  (let
    (
      (property (unwrap! (get-property property-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner property)) err-unauthorized)
    (asserts! (> new-price u0) err-invalid-amount)
    
    (map-set properties
      { property-id: property-id }
      (merge property { 
        price-per-share: new-price,
        updated-at: stacks-block-height
      })
    )
    (ok true)
  )
)

(define-public (set-property-status (property-id uint) (active bool))
  (let
    (
      (property (unwrap! (get-property property-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner property)) err-unauthorized)
    
    (map-set properties
      { property-id: property-id }
      (merge property { 
        is-active: active,
        updated-at: stacks-block-height
      })
    )
    (ok true)
  )
)

(define-public (add-compliance-record
  (property-id uint)
  (jurisdiction (string-ascii 64))
  (compliance-status (string-ascii 32))
  (last-audit-date uint)
  (next-audit-date uint)
  (regulatory-notes (string-ascii 256))
)
  (let
    (
      (property (unwrap! (get-property property-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner property)) err-unauthorized)
    
    (map-set compliance-records
      { property-id: property-id }
      {
        jurisdiction: jurisdiction,
        compliance-status: compliance-status,
        last-audit-date: last-audit-date,
        next-audit-date: next-audit-date,
        regulatory-notes: regulatory-notes
      }
    )
    (ok true)
  )
)

(define-public (update-compliance-status
  (property-id uint)
  (compliance-status (string-ascii 32))
  (audit-date uint)
)
  (let
    (
      (property (unwrap! (get-property property-id) err-not-found))
      (compliance (unwrap! (get-compliance-record property-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner property)) err-unauthorized)
    
    (map-set compliance-records
      { property-id: property-id }
      (merge compliance {
        compliance-status: compliance-status,
        last-audit-date: audit-date
      })
    )
    (ok true)
  )
)

;; title: property-registry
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

