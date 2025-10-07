;; Patient Data Registry Smart Contract
;; A comprehensive smart contract for secure healthcare data management
;; Features: encrypted data storage, access control, audit trails, and patient consent

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_PATIENT_NOT_FOUND (err u101))
(define-constant ERR_DATA_ALREADY_EXISTS (err u102))
(define-constant ERR_INVALID_DATA_HASH (err u103))
(define-constant ERR_ACCESS_DENIED (err u104))
(define-constant ERR_CONSENT_REQUIRED (err u105))
(define-constant ERR_INVALID_PROVIDER (err u106))
(define-constant ERR_DATA_EXPIRED (err u107))

;; Data variables
(define-data-var next-patient-id uint u1)
(define-data-var next-data-id uint u1)
(define-data-var contract-paused bool false)

;; Data structures
(define-map patient-registry
    { patient-id: uint }
    {
        patient-address: principal,
        encrypted-personal-info: (string-ascii 256),
        data-hash: (buff 32),
        registration-timestamp: uint,
        last-updated: uint,
        consent-status: bool,
        authorized-providers: (list 10 principal),
        status: (string-ascii 20)
    }
)

(define-map health-data-records
    { data-id: uint }
    {
        patient-id: uint,
        provider: principal,
        encrypted-data: (string-ascii 512),
        data-type: (string-ascii 50),
        data-hash: (buff 32),
        timestamp: uint,
        expiry-date: (optional uint),
        access-count: uint,
        verification-status: bool,
        tags: (list 5 (string-ascii 30))
    }
)

(define-map provider-registry
    { provider: principal }
    {
        name: (string-ascii 100),
        license-number: (string-ascii 50),
        specialty: (string-ascii 50),
        verified: bool,
        registration-date: uint,
        patient-count: uint
    }
)

(define-map access-logs
    { log-id: uint }
    {
        patient-id: uint,
        data-id: uint,
        accessor: principal,
        access-type: (string-ascii 20),
        timestamp: uint,
        purpose: (string-ascii 100)
    }
)

(define-map patient-address-to-id
    { patient-address: principal }
    { patient-id: uint }
)

;; Data access functions
(define-private (is-contract-owner)
    (is-eq tx-sender CONTRACT_OWNER)
)

(define-private (is-authorized-provider (patient-id uint) (provider principal))
    (match (map-get? patient-registry { patient-id: patient-id })
        patient-data
        (is-some (index-of (get authorized-providers patient-data) provider))
        false
    )
)

(define-private (is-patient-owner (patient-id uint))
    (match (map-get? patient-registry { patient-id: patient-id })
        patient-data
        (is-eq tx-sender (get patient-address patient-data))
        false
    )
)

(define-private (increment-patient-id)
    (let ((current-id (var-get next-patient-id)))
        (var-set next-patient-id (+ current-id u1))
        current-id
    )
)

(define-private (increment-data-id)
    (let ((current-id (var-get next-data-id)))
        (var-set next-data-id (+ current-id u1))
        current-id
    )
)

;; Public functions

;; Register a new patient
(define-public (register-patient 
    (encrypted-personal-info (string-ascii 256))
    (data-hash (buff 32))
)
    (let (
        (patient-id (increment-patient-id))
        (timestamp burn-block-height)
    )
        (if (var-get contract-paused)
            ERR_NOT_AUTHORIZED
            (begin
                (map-set patient-registry
                    { patient-id: patient-id }
                    {
                        patient-address: tx-sender,
                        encrypted-personal-info: encrypted-personal-info,
                        data-hash: data-hash,
                        registration-timestamp: timestamp,
                        last-updated: timestamp,
                        consent-status: true,
                        authorized-providers: (list),
                        status: "active"
                    }
                )
                (map-set patient-address-to-id
                    { patient-address: tx-sender }
                    { patient-id: patient-id }
                )
                (ok patient-id)
            )
        )
    )
)

;; Register a healthcare provider
(define-public (register-provider
    (name (string-ascii 100))
    (license-number (string-ascii 50))
    (specialty (string-ascii 50))
)
    (if (var-get contract-paused)
        ERR_NOT_AUTHORIZED
        (begin
            (map-set provider-registry
                { provider: tx-sender }
                {
                    name: name,
                    license-number: license-number,
                    specialty: specialty,
                    verified: false,
                    registration-date: burn-block-height,
                    patient-count: u0
                }
            )
            (ok true)
        )
    )
)

;; Authorize a provider for patient data access
(define-public (authorize-provider (patient-id uint) (provider principal))
    (let (
        (patient-data (unwrap! (map-get? patient-registry { patient-id: patient-id }) ERR_PATIENT_NOT_FOUND))
        (current-providers (get authorized-providers patient-data))
    )
        (if (and 
                (is-patient-owner patient-id)
                (get consent-status patient-data)
                (is-some (map-get? provider-registry { provider: provider }))
            )
            (begin
                (map-set patient-registry
                    { patient-id: patient-id }
                    (merge patient-data {
                        authorized-providers: (unwrap! (as-max-len? (append current-providers provider) u10) ERR_NOT_AUTHORIZED),
                        last-updated: burn-block-height
                    })
                )
                (ok true)
            )
            ERR_NOT_AUTHORIZED
        )
    )
)

;; Add health data record
(define-public (add-health-data
    (patient-id uint)
    (encrypted-data (string-ascii 512))
    (data-type (string-ascii 50))
    (data-hash (buff 32))
    (expiry-date (optional uint))
    (tags (list 5 (string-ascii 30)))
)
    (let (
        (data-id (increment-data-id))
        (patient-data (unwrap! (map-get? patient-registry { patient-id: patient-id }) ERR_PATIENT_NOT_FOUND))
    )
        (if (and
                (or (is-patient-owner patient-id) (is-authorized-provider patient-id tx-sender))
                (get consent-status patient-data)
                (not (var-get contract-paused))
            )
            (begin
                (map-set health-data-records
                    { data-id: data-id }
                    {
                        patient-id: patient-id,
                        provider: tx-sender,
                        encrypted-data: encrypted-data,
                        data-type: data-type,
                        data-hash: data-hash,
                timestamp: burn-block-height,
                        expiry-date: expiry-date,
                        access-count: u0,
                        verification-status: true,
                        tags: tags
                    }
                )
                (ok data-id)
            )
            ERR_ACCESS_DENIED
        )
    )
)

;; Update patient consent status
(define-public (update-consent-status (patient-id uint) (consent bool))
    (let (
        (patient-data (unwrap! (map-get? patient-registry { patient-id: patient-id }) ERR_PATIENT_NOT_FOUND))
    )
        (if (is-patient-owner patient-id)
            (begin
                (map-set patient-registry
                    { patient-id: patient-id }
                    (merge patient-data {
                        consent-status: consent,
                        last-updated: burn-block-height
                    })
                )
                (ok true)
            )
            ERR_NOT_AUTHORIZED
        )
    )
)

;; Verify provider (admin only)
(define-public (verify-provider (provider principal))
    (let (
        (provider-data (unwrap! (map-get? provider-registry { provider: provider }) ERR_INVALID_PROVIDER))
    )
        (if (is-contract-owner)
            (begin
                (map-set provider-registry
                    { provider: provider }
                    (merge provider-data { verified: true })
                )
                (ok true)
            )
            ERR_NOT_AUTHORIZED
        )
    )
)

;; Emergency pause contract (admin only)
(define-public (pause-contract (pause bool))
    (if (is-contract-owner)
        (begin
            (var-set contract-paused pause)
            (ok true)
        )
        ERR_NOT_AUTHORIZED
    )
)

;; Read-only functions

;; Get patient data by ID
(define-read-only (get-patient-data (patient-id uint))
    (map-get? patient-registry { patient-id: patient-id })
)

;; Get patient ID by address
(define-read-only (get-patient-id (patient-address principal))
    (map-get? patient-address-to-id { patient-address: patient-address })
)

;; Get health data record
(define-read-only (get-health-data (data-id uint))
    (map-get? health-data-records { data-id: data-id })
)

;; Get provider information
(define-read-only (get-provider-info (provider principal))
    (map-get? provider-registry { provider: provider })
)

;; Check if provider is authorized for patient
(define-read-only (is-provider-authorized (patient-id uint) (provider principal))
    (is-authorized-provider patient-id provider)
)

;; Get contract status
(define-read-only (get-contract-status)
    {
        paused: (var-get contract-paused),
        total-patients: (- (var-get next-patient-id) u1),
        total-data-records: (- (var-get next-data-id) u1),
        contract-owner: CONTRACT_OWNER
    }
)
