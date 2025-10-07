;; Prediction Contract Smart Contract
;; AI-based diagnostic predictions and outcome tracking system
;; Features: prediction logging, outcome verification, model performance tracking

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u200))
(define-constant ERR_PREDICTION_NOT_FOUND (err u201))
(define-constant ERR_INVALID_CONFIDENCE (err u202))
(define-constant ERR_ALREADY_VERIFIED (err u203))
(define-constant ERR_INVALID_MODEL (err u204))
(define-constant ERR_PREDICTION_EXPIRED (err u205))
(define-constant ERR_INSUFFICIENT_DATA (err u206))
(define-constant ERR_INVALID_OUTCOME (err u207))

;; Prediction confidence levels
(define-constant CONFIDENCE_LOW u25)
(define-constant CONFIDENCE_MEDIUM u50)
(define-constant CONFIDENCE_HIGH u75)
(define-constant CONFIDENCE_VERY_HIGH u90)

;; Model performance thresholds
(define-constant MIN_ACCURACY_THRESHOLD u70)
(define-constant MIN_PREDICTIONS_FOR_STATS u10)

;; Data variables
(define-data-var next-prediction-id uint u1)
(define-data-var next-model-id uint u1)
(define-data-var contract-paused bool false)
(define-data-var total-predictions uint u0)
(define-data-var total-verified-predictions uint u0)

;; AI Model registry
(define-map ai-models
    { model-id: uint }
    {
        model-name: (string-ascii 100),
        model-version: (string-ascii 20),
        creator: principal,
        specialty: (string-ascii 50),
        accuracy-rate: uint,
        total-predictions: uint,
        correct-predictions: uint,
        creation-timestamp: uint,
        last-updated: uint,
        active: bool
    }
)

;; Prediction records
(define-map prediction-records
    { prediction-id: uint }
    {
        patient-id: uint,
        model-id: uint,
        provider: principal,
        prediction-data: (string-ascii 512),
        confidence-score: uint,
        predicted-condition: (string-ascii 100),
        risk-factors: (list 10 (string-ascii 50)),
        recommendation: (string-ascii 256),
        timestamp: uint,
        expiry-date: uint,
        verification-status: (string-ascii 20),
        actual-outcome: (optional (string-ascii 100)),
        outcome-timestamp: (optional uint),
        feedback-score: (optional uint)
    }
)

;; Model performance tracking
(define-map model-performance
    { model-id: uint, time-period: uint }
    {
        predictions-made: uint,
        correct-predictions: uint,
        accuracy-percentage: uint,
        average-confidence: uint,
        total-feedback-score: uint,
        feedback-count: uint
    }
)

;; Provider prediction statistics
(define-map provider-stats
    { provider: principal }
    {
        total-predictions: uint,
        verified-predictions: uint,
        accuracy-rate: uint,
        average-confidence: uint,
        specialties: (list 5 (string-ascii 50))
    }
)

;; Patient prediction history
(define-map patient-predictions
    { patient-id: uint }
    { prediction-ids: (list 50 uint) }
)

;; Private helper functions
(define-private (is-contract-owner)
    (is-eq tx-sender CONTRACT_OWNER)
)

(define-private (increment-prediction-id)
    (let ((current-id (var-get next-prediction-id)))
        (var-set next-prediction-id (+ current-id u1))
        current-id
    )
)

(define-private (increment-model-id)
    (let ((current-id (var-get next-model-id)))
        (var-set next-model-id (+ current-id u1))
        current-id
    )
)

(define-private (is-valid-confidence (confidence uint))
    (and (>= confidence u0) (<= confidence u100))
)

(define-private (calculate-accuracy (correct uint) (total uint))
    (if (is-eq total u0)
        u0
        (/ (* correct u100) total)
    )
)

(define-private (get-time-period (timestamp uint))
    ;; Group by week (assuming block-height represents time)
    (/ timestamp u1008) ;; Approximately 1 week in blocks
)

;; Public functions

;; Register a new AI model
(define-public (register-model
    (model-name (string-ascii 100))
    (model-version (string-ascii 20))
    (specialty (string-ascii 50))
)
    (let (
        (model-id (increment-model-id))
        (timestamp burn-block-height)
    )
        (if (var-get contract-paused)
            ERR_NOT_AUTHORIZED
            (begin
                (map-set ai-models
                    { model-id: model-id }
                    {
                        model-name: model-name,
                        model-version: model-version,
                        creator: tx-sender,
                        specialty: specialty,
                        accuracy-rate: u0,
                        total-predictions: u0,
                        correct-predictions: u0,
                        creation-timestamp: timestamp,
                        last-updated: timestamp,
                        active: true
                    }
                )
                (ok model-id)
            )
        )
    )
)

;; Create a new prediction
(define-public (create-prediction
    (patient-id uint)
    (model-id uint)
    (prediction-data (string-ascii 512))
    (confidence-score uint)
    (predicted-condition (string-ascii 100))
    (risk-factors (list 10 (string-ascii 50)))
    (recommendation (string-ascii 256))
    (expiry-days uint)
)
    (let (
        (prediction-id (increment-prediction-id))
        (timestamp burn-block-height)
        (expiry-date (+ timestamp (* expiry-days u144))) ;; Assuming ~144 blocks per day
        (model-data (unwrap! (map-get? ai-models { model-id: model-id }) ERR_INVALID_MODEL))
        (current-predictions (default-to (list) (get prediction-ids (map-get? patient-predictions { patient-id: patient-id }))))
    )
        (if (and
                (not (var-get contract-paused))
                (is-valid-confidence confidence-score)
                (get active model-data)
            )
            (begin
                ;; Create prediction record
                (map-set prediction-records
                    { prediction-id: prediction-id }
                    {
                        patient-id: patient-id,
                        model-id: model-id,
                        provider: tx-sender,
                        prediction-data: prediction-data,
                        confidence-score: confidence-score,
                        predicted-condition: predicted-condition,
                        risk-factors: risk-factors,
                        recommendation: recommendation,
                        timestamp: timestamp,
                        expiry-date: expiry-date,
                        verification-status: "pending",
                        actual-outcome: none,
                        outcome-timestamp: none,
                        feedback-score: none
                    }
                )
                
                ;; Update patient prediction history
                (map-set patient-predictions
                    { patient-id: patient-id }
                    { prediction-ids: (unwrap! (as-max-len? (append current-predictions prediction-id) u50) ERR_INSUFFICIENT_DATA) }
                )
                
                ;; Update model statistics
                (map-set ai-models
                    { model-id: model-id }
                    (merge model-data {
                        total-predictions: (+ (get total-predictions model-data) u1),
                        last-updated: timestamp
                    })
                )
                
                ;; Update global counters
                (var-set total-predictions (+ (var-get total-predictions) u1))
                
                (ok prediction-id)
            )
            (if (not (is-valid-confidence confidence-score))
                ERR_INVALID_CONFIDENCE
                (if (not (get active model-data))
                    ERR_INVALID_MODEL
                    ERR_NOT_AUTHORIZED
                )
            )
        )
    )
)

;; Verify prediction outcome
(define-public (verify-prediction-outcome
    (prediction-id uint)
    (actual-outcome (string-ascii 100))
    (feedback-score uint)
)
    (let (
        (prediction-data (unwrap! (map-get? prediction-records { prediction-id: prediction-id }) ERR_PREDICTION_NOT_FOUND))
        (model-id (get model-id prediction-data))
        (model-data (unwrap! (map-get? ai-models { model-id: model-id }) ERR_INVALID_MODEL))
        (timestamp burn-block-height)
        (is-correct (if (is-eq (get predicted-condition prediction-data) actual-outcome) u1 u0))
        (time-period (get-time-period timestamp))
    )
        (if (and
                (or (is-eq tx-sender (get provider prediction-data)) (is-contract-owner))
                (is-eq (get verification-status prediction-data) "pending")
                (>= timestamp (get timestamp prediction-data))
                (<= feedback-score u10)
            )
            (begin
                ;; Update prediction record
                (map-set prediction-records
                    { prediction-id: prediction-id }
                    (merge prediction-data {
                        verification-status: "verified",
                        actual-outcome: (some actual-outcome),
                        outcome-timestamp: (some timestamp),
                        feedback-score: (some feedback-score)
                    })
                )
                
                ;; Update model accuracy
                (let ((new-correct (+ (get correct-predictions model-data) is-correct)))
                    (map-set ai-models
                        { model-id: model-id }
                        (merge model-data {
                            correct-predictions: new-correct,
                            accuracy-rate: (calculate-accuracy new-correct (get total-predictions model-data)),
                            last-updated: timestamp
                        })
                    )
                )
                
                ;; Update performance tracking
                (let (
                    (current-perf (default-to 
                        {
                            predictions-made: u0,
                            correct-predictions: u0,
                            accuracy-percentage: u0,
                            average-confidence: u0,
                            total-feedback-score: u0,
                            feedback-count: u0
                        }
                        (map-get? model-performance { model-id: model-id, time-period: time-period })
                    ))
                )
                    (map-set model-performance
                        { model-id: model-id, time-period: time-period }
                        {
                            predictions-made: (+ (get predictions-made current-perf) u1),
                            correct-predictions: (+ (get correct-predictions current-perf) is-correct),
                            accuracy-percentage: (calculate-accuracy 
                                (+ (get correct-predictions current-perf) is-correct)
                                (+ (get predictions-made current-perf) u1)
                            ),
                            average-confidence: (/ 
                                (+ (* (get average-confidence current-perf) (get predictions-made current-perf)) (get confidence-score prediction-data))
                                (+ (get predictions-made current-perf) u1)
                            ),
                            total-feedback-score: (+ (get total-feedback-score current-perf) feedback-score),
                            feedback-count: (+ (get feedback-count current-perf) u1)
                        }
                    )
                )
                
                ;; Update global counter
                (var-set total-verified-predictions (+ (var-get total-verified-predictions) u1))
                
                (ok true)
            )
            ERR_NOT_AUTHORIZED
        )
    )
)

;; Update model status (activate/deactivate)
(define-public (update-model-status (model-id uint) (active bool))
    (let (
        (model-data (unwrap! (map-get? ai-models { model-id: model-id }) ERR_INVALID_MODEL))
    )
        (if (or (is-contract-owner) (is-eq tx-sender (get creator model-data)))
            (begin
                (map-set ai-models
                    { model-id: model-id }
                    (merge model-data {
                        active: active,
                        last-updated: burn-block-height
                    })
                )
                (ok true)
            )
            ERR_NOT_AUTHORIZED
        )
    )
)

;; Emergency pause contract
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

;; Get prediction by ID
(define-read-only (get-prediction (prediction-id uint))
    (map-get? prediction-records { prediction-id: prediction-id })
)

;; Get model information
(define-read-only (get-model-info (model-id uint))
    (map-get? ai-models { model-id: model-id })
)

;; Get model performance for specific time period
(define-read-only (get-model-performance (model-id uint) (time-period uint))
    (map-get? model-performance { model-id: model-id, time-period: time-period })
)

;; Get patient prediction history
(define-read-only (get-patient-predictions (patient-id uint))
    (map-get? patient-predictions { patient-id: patient-id })
)

;; Get provider statistics
(define-read-only (get-provider-stats (provider principal))
    (map-get? provider-stats { provider: provider })
)

;; Get contract statistics
(define-read-only (get-contract-stats)
    {
        total-predictions: (var-get total-predictions),
        total-verified-predictions: (var-get total-verified-predictions),
        total-models: (- (var-get next-model-id) u1),
        verification-rate: (if (> (var-get total-predictions) u0)
            (/ (* (var-get total-verified-predictions) u100) (var-get total-predictions))
            u0
        ),
        contract-paused: (var-get contract-paused)
    }
)

;; Check if model meets accuracy threshold
(define-read-only (is-model-performing (model-id uint))
    (match (map-get? ai-models { model-id: model-id })
        model-data
        {
            meets-threshold: (>= (get accuracy-rate model-data) MIN_ACCURACY_THRESHOLD),
            sufficient-data: (>= (get total-predictions model-data) MIN_PREDICTIONS_FOR_STATS),
            accuracy-rate: (get accuracy-rate model-data),
            total-predictions: (get total-predictions model-data)
        }
        {
            meets-threshold: false,
            sufficient-data: false,
            accuracy-rate: u0,
            total-predictions: u0
        }
    )
)
