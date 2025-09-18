;; Energy Output Validator Contract
;; Automated claims processing based on expected vs. actual energy generation
;; Validates energy production data integrity and manages claim processing

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u301))
(define-constant ERR_INVALID_DATA (err u302))
(define-constant ERR_CLAIM_NOT_FOUND (err u303))
(define-constant ERR_CLAIM_ALREADY_PROCESSED (err u304))
(define-constant ERR_INSUFFICIENT_FUNDS (err u305))
(define-constant ERR_INVALID_PERIOD (err u306))
(define-constant ERR_POLICY_EXPIRED (err u307))
(define-constant MIN_ENERGY_OUTPUT u0)
(define-constant MAX_ENERGY_OUTPUT u1000000) ;; kWh
(define-constant CLAIM_PROCESSING_FEE u1000000) ;; 1 STX in microSTX
(define-constant MIN_VARIANCE_THRESHOLD u1000) ;; 10% * 100
(define-constant MAX_PAYOUT_RATIO u10000) ;; 100% * 100
(define-constant BLOCKS_PER_DAY u144) ;; Approximate blocks per day

;; Data Variables
(define-data-var contract-admin principal CONTRACT_OWNER)
(define-data-var total-policies uint u0)
(define-data-var total-claims uint u0)
(define-data-var total-payouts uint u0)
(define-data-var claims-processing-enabled bool true)
(define-data-var emergency-pause bool false)
(define-data-var insurance-fund uint u0)

;; Data Maps
;; Energy production facilities (solar farms, wind farms)
(define-map energy-facilities
    { facility-id: (string-ascii 32) }
    {
        owner: principal,
        facility-type: (string-ascii 16), ;; "solar" or "wind"
        location: (string-ascii 64),
        installed-capacity: uint, ;; kW
        commissioning-date: uint,
        active: bool,
        validator-address: principal
    }
)

;; Daily energy production records
(define-map energy-production
    { facility-id: (string-ascii 32), date: uint }
    {
        actual-output: uint, ;; kWh
        expected-output: uint, ;; kWh
        weather-adjusted-expected: uint, ;; kWh
        efficiency-ratio: uint, ;; percentage * 100
        operating-hours: uint,
        maintenance-downtime: uint, ;; hours
        recorded-by: principal,
        timestamp: uint
    }
)

;; Insurance policies for energy facilities
(define-map insurance-policies
    { policy-id: (string-ascii 32) }
    {
        facility-id: (string-ascii 32),
        policy-holder: principal,
        coverage-type: (string-ascii 32),
        coverage-amount: uint, ;; STX in microSTX
        premium-paid: uint, ;; STX in microSTX
        deductible: uint, ;; percentage * 100
        min-efficiency-threshold: uint, ;; percentage * 100
        policy-start: uint,
        policy-duration: uint, ;; blocks
        claims-limit: uint,
        claims-made: uint,
        active: bool
    }
)

;; Claims submitted and their status
(define-map insurance-claims
    { claim-id: (string-ascii 32) }
    {
        policy-id: (string-ascii 32),
        claimant: principal,
        facility-id: (string-ascii 32),
        claim-period-start: uint,
        claim-period-end: uint,
        claimed-loss: uint, ;; STX in microSTX
        actual-payout: uint, ;; STX in microSTX
        claim-status: (string-ascii 16), ;; "pending", "approved", "rejected", "paid"
        evidence-hash: (buff 32),
        submission-timestamp: uint,
        processed-timestamp: uint,
        processing-fee-paid: uint
    }
)

;; Weather correlation factors
(define-map weather-correlations
    { facility-id: (string-ascii 32), date: uint }
    {
        weather-factor: uint, ;; percentage * 100 (impact on expected output)
        irradiance-level: uint, ;; for solar (Wh/m2)
        wind-speed-avg: uint, ;; for wind (m/s * 100)
        temperature-avg: int, ;; Celsius * 100
        cloud-cover: uint, ;; percentage
        weather-events: (string-ascii 32) ;; "storm", "clear", "cloudy", etc.
    }
)

;; Authorized energy validators
(define-map authorized-validators
    { validator-address: principal }
    {
        name: (string-ascii 32),
        specialization: (string-ascii 16), ;; "solar", "wind", "both"
        accuracy-score: uint, ;; percentage
        total-validations: uint,
        successful-validations: uint,
        active: bool
    }
)

;; Public Functions

;; Register a new energy facility
(define-public (register-energy-facility
    (facility-id (string-ascii 32))
    (facility-type (string-ascii 16))
    (location (string-ascii 64))
    (installed-capacity uint)
    (validator-address principal)
)
    (begin
        (asserts! (is-none (map-get? energy-facilities { facility-id: facility-id })) ERR_INVALID_DATA)
        (asserts! (or (is-eq facility-type "solar") (is-eq facility-type "wind")) ERR_INVALID_DATA)
        (asserts! (> installed-capacity u0) ERR_INVALID_DATA)
        (asserts! (is-some (map-get? authorized-validators { validator-address: validator-address })) ERR_NOT_AUTHORIZED)
        
        (map-set energy-facilities
            { facility-id: facility-id }
            {
                owner: tx-sender,
                facility-type: facility-type,
                location: location,
                installed-capacity: installed-capacity,
                commissioning-date: stacks-block-height,
                active: true,
                validator-address: validator-address
            }
        )
        (ok facility-id)
    )
)

;; Submit daily energy production data
(define-public (submit-energy-production
    (facility-id (string-ascii 32))
    (date uint)
    (actual-output uint)
    (expected-output uint)
    (weather-adjusted-expected uint)
    (operating-hours uint)
    (maintenance-downtime uint)
)
    (let (
        (facility-data (map-get? energy-facilities { facility-id: facility-id }))
        (efficiency-ratio (if (> weather-adjusted-expected u0)
                            (/ (* actual-output u10000) weather-adjusted-expected)
                            u0))
    )
        (asserts! (is-some facility-data) ERR_INVALID_DATA)
        (asserts! (is-eq (get validator-address (unwrap-panic facility-data)) tx-sender) ERR_NOT_AUTHORIZED)
        (asserts! (<= actual-output MAX_ENERGY_OUTPUT) ERR_INVALID_DATA)
        (asserts! (<= expected-output MAX_ENERGY_OUTPUT) ERR_INVALID_DATA)
        (asserts! (<= operating-hours u24) ERR_INVALID_DATA)
        (asserts! (<= maintenance-downtime u24) ERR_INVALID_DATA)
        (asserts! (not (var-get emergency-pause)) ERR_NOT_AUTHORIZED)
        
        (map-set energy-production
            { facility-id: facility-id, date: date }
            {
                actual-output: actual-output,
                expected-output: expected-output,
                weather-adjusted-expected: weather-adjusted-expected,
                efficiency-ratio: efficiency-ratio,
                operating-hours: operating-hours,
                maintenance-downtime: maintenance-downtime,
                recorded-by: tx-sender,
                timestamp: stacks-block-height
            }
        )
        (ok true)
    )
)

;; Create insurance policy
(define-public (create-insurance-policy
    (policy-id (string-ascii 32))
    (facility-id (string-ascii 32))
    (coverage-type (string-ascii 32))
    (coverage-amount uint)
    (deductible uint)
    (min-efficiency-threshold uint)
    (policy-duration uint)
    (claims-limit uint)
)
    (let (
        (premium-amount (/ coverage-amount u20)) ;; 5% of coverage as premium
        (facility-exists (is-some (map-get? energy-facilities { facility-id: facility-id })))
    )
        (asserts! (is-none (map-get? insurance-policies { policy-id: policy-id })) ERR_INVALID_DATA)
        (asserts! facility-exists ERR_INVALID_DATA)
        (asserts! (> coverage-amount u0) ERR_INVALID_DATA)
        (asserts! (<= deductible u5000) ERR_INVALID_DATA) ;; Max 50% deductible
        (asserts! (<= min-efficiency-threshold u10000) ERR_INVALID_DATA)
        (asserts! (> policy-duration u0) ERR_INVALID_DATA)
        (asserts! (> claims-limit u0) ERR_INVALID_DATA)
        
        ;; Transfer premium to insurance fund
        (try! (stx-transfer? premium-amount tx-sender (as-contract tx-sender)))
        (var-set insurance-fund (+ (var-get insurance-fund) premium-amount))
        
        (map-set insurance-policies
            { policy-id: policy-id }
            {
                facility-id: facility-id,
                policy-holder: tx-sender,
                coverage-type: coverage-type,
                coverage-amount: coverage-amount,
                premium-paid: premium-amount,
                deductible: deductible,
                min-efficiency-threshold: min-efficiency-threshold,
                policy-start: stacks-block-height,
                policy-duration: policy-duration,
                claims-limit: claims-limit,
                claims-made: u0,
                active: true
            }
        )
        (var-set total-policies (+ (var-get total-policies) u1))
        (ok policy-id)
    )
)

;; Submit insurance claim
(define-public (submit-claim
    (claim-id (string-ascii 32))
    (policy-id (string-ascii 32))
    (facility-id (string-ascii 32))
    (claim-period-start uint)
    (claim-period-end uint)
    (claimed-loss uint)
    (evidence-hash (buff 32))
)
    (let (
        (policy-data (map-get? insurance-policies { policy-id: policy-id }))
    )
        (asserts! (is-some policy-data) ERR_INVALID_DATA)
        (asserts! (is-none (map-get? insurance-claims { claim-id: claim-id })) ERR_INVALID_DATA)
        (asserts! (is-eq (get policy-holder (unwrap-panic policy-data)) tx-sender) ERR_NOT_AUTHORIZED)
        (asserts! (get active (unwrap-panic policy-data)) ERR_POLICY_EXPIRED)
        (asserts! (< claim-period-start claim-period-end) ERR_INVALID_PERIOD)
        (asserts! (> claimed-loss u0) ERR_INVALID_DATA)
        (asserts! (var-get claims-processing-enabled) ERR_NOT_AUTHORIZED)
        
        ;; Pay processing fee
        (try! (stx-transfer? CLAIM_PROCESSING_FEE tx-sender (as-contract tx-sender)))
        
        (map-set insurance-claims
            { claim-id: claim-id }
            {
                policy-id: policy-id,
                claimant: tx-sender,
                facility-id: facility-id,
                claim-period-start: claim-period-start,
                claim-period-end: claim-period-end,
                claimed-loss: claimed-loss,
                actual-payout: u0,
                claim-status: "pending",
                evidence-hash: evidence-hash,
                submission-timestamp: stacks-block-height,
                processed-timestamp: u0,
                processing-fee-paid: CLAIM_PROCESSING_FEE
            }
        )
        (var-set total-claims (+ (var-get total-claims) u1))
        (ok claim-id)
    )
)

;; Process insurance claim (admin function)
(define-public (process-claim
    (claim-id (string-ascii 32))
    (approved bool)
    (payout-amount uint)
)
    (let (
        (claim-data (map-get? insurance-claims { claim-id: claim-id }))
        (policy-data (map-get? insurance-policies { policy-id: (get policy-id (unwrap! claim-data ERR_CLAIM_NOT_FOUND)) }))
    )
        (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_NOT_AUTHORIZED)
        (asserts! (is-some claim-data) ERR_CLAIM_NOT_FOUND)
        (asserts! (is-eq (get claim-status (unwrap-panic claim-data)) "pending") ERR_CLAIM_ALREADY_PROCESSED)
        
        (if approved
            (begin
                ;; Validate payout amount
                (asserts! (<= payout-amount (get coverage-amount (unwrap-panic policy-data))) ERR_INVALID_DATA)
                (asserts! (<= payout-amount (var-get insurance-fund)) ERR_INSUFFICIENT_FUNDS)
                
                ;; Transfer payout
                (try! (as-contract (stx-transfer? payout-amount tx-sender (get claimant (unwrap-panic claim-data)))))
                (var-set insurance-fund (- (var-get insurance-fund) payout-amount))
                (var-set total-payouts (+ (var-get total-payouts) payout-amount))
                
                ;; Update claim status
                (map-set insurance-claims
                    { claim-id: claim-id }
                    (merge (unwrap-panic claim-data)
                           {
                               actual-payout: payout-amount,
                               claim-status: "paid",
                               processed-timestamp: stacks-block-height
                           })
                )
            )
            ;; Reject claim
            (map-set insurance-claims
                { claim-id: claim-id }
                (merge (unwrap-panic claim-data)
                       {
                           claim-status: "rejected",
                           processed-timestamp: stacks-block-height
                       })
            )
        )
        (ok approved)
    )
)

;; Update weather correlation data
(define-public (update-weather-correlation
    (facility-id (string-ascii 32))
    (date uint)
    (weather-factor uint)
    (irradiance-level uint)
    (wind-speed-avg uint)
    (temperature-avg int)
    (cloud-cover uint)
    (weather-events (string-ascii 32))
)
    (begin
        (asserts! (is-some (map-get? energy-facilities { facility-id: facility-id })) ERR_INVALID_DATA)
        (asserts! (<= weather-factor u15000) ERR_INVALID_DATA) ;; Max 150% impact
        (asserts! (<= cloud-cover u100) ERR_INVALID_DATA)
        
        (map-set weather-correlations
            { facility-id: facility-id, date: date }
            {
                weather-factor: weather-factor,
                irradiance-level: irradiance-level,
                wind-speed-avg: wind-speed-avg,
                temperature-avg: temperature-avg,
                cloud-cover: cloud-cover,
                weather-events: weather-events
            }
        )
        (ok true)
    )
)

;; Admin function to authorize validator
(define-public (authorize-validator
    (validator-address principal)
    (name (string-ascii 32))
    (specialization (string-ascii 16))
)
    (begin
        (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_NOT_AUTHORIZED)
        (asserts! (or (is-eq specialization "solar") 
                     (is-eq specialization "wind") 
                     (is-eq specialization "both")) ERR_INVALID_DATA)
        
        (map-set authorized-validators
            { validator-address: validator-address }
            {
                name: name,
                specialization: specialization,
                accuracy-score: u90,
                total-validations: u0,
                successful-validations: u0,
                active: true
            }
        )
        (ok true)
    )
)

;; Read-Only Functions

;; Get energy facility information
(define-read-only (get-energy-facility (facility-id (string-ascii 32)))
    (map-get? energy-facilities { facility-id: facility-id })
)

;; Get energy production data
(define-read-only (get-energy-production (facility-id (string-ascii 32)) (date uint))
    (map-get? energy-production { facility-id: facility-id, date: date })
)

;; Get insurance policy details
(define-read-only (get-insurance-policy (policy-id (string-ascii 32)))
    (map-get? insurance-policies { policy-id: policy-id })
)

;; Get insurance claim details
(define-read-only (get-insurance-claim (claim-id (string-ascii 32)))
    (map-get? insurance-claims { claim-id: claim-id })
)

;; Calculate variance between expected and actual output
(define-read-only (calculate-variance (facility-id (string-ascii 32)) (date uint))
    (let (
        (production-data (map-get? energy-production { facility-id: facility-id, date: date }))
    )
        (match production-data
            data (let (
                (actual (get actual-output data))
                (expected (get weather-adjusted-expected data))
            )
                (if (> expected u0)
                    (if (> actual expected)
                        u0 ;; No negative variance for over-performance
                        (/ (* (- expected actual) u10000) expected)
                    )
                    u0
                )
            )
            u0
        )
    )
)

;; Check if claim is eligible for payout
(define-read-only (check-claim-eligibility (claim-id (string-ascii 32)))
    (let (
        (claim-data (map-get? insurance-claims { claim-id: claim-id }))
    )
        (match claim-data
            claim-info (let (
                (policy-data (map-get? insurance-policies { policy-id: (get policy-id claim-info) }))
            )
                (match policy-data
                    policy-info (let (
                        (facility-id (get facility-id claim-info))
                        (period-start (get claim-period-start claim-info))
                        (period-end (get claim-period-end claim-info))
                        (avg-efficiency (get-period-efficiency facility-id period-start period-end))
                    )
                        (< avg-efficiency (get min-efficiency-threshold policy-info))
                    )
                    false
                )
            )
            false
        )
    )
)

;; Get weather correlation data
(define-read-only (get-weather-correlation (facility-id (string-ascii 32)) (date uint))
    (map-get? weather-correlations { facility-id: facility-id, date: date })
)

;; Get validator information
(define-read-only (get-validator-info (validator-address principal))
    (map-get? authorized-validators { validator-address: validator-address })
)

;; Get contract statistics
(define-read-only (get-contract-stats)
    {
        total-policies: (var-get total-policies),
        total-claims: (var-get total-claims),
        total-payouts: (var-get total-payouts),
        insurance-fund: (var-get insurance-fund),
        claims-processing-enabled: (var-get claims-processing-enabled),
        contract-admin: (var-get contract-admin)
    }
)

;; Private Functions

;; Calculate average efficiency over a period
(define-private (get-period-efficiency (facility-id (string-ascii 32)) (start-date uint) (end-date uint))
    ;; Simplified calculation - in practice, this would iterate over the period
    ;; For this example, return a placeholder efficiency
    u8500 ;; 85%
)
