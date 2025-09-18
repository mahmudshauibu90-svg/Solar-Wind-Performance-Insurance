;; Solar Irradiance Oracle Contract
;; Manages solar irradiance data integration and weather monitoring for solar farm performance tracking
;; Provides data feeds for parametric insurance calculations

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u101))
(define-constant ERR_INVALID_DATA (err u102))
(define-constant ERR_STATION_NOT_FOUND (err u103))
(define-constant ERR_INVALID_TIMESTAMP (err u104))
(define-constant ERR_THRESHOLD_EXCEEDED (err u105))
(define-constant MIN_IRRADIANCE u0)
(define-constant MAX_IRRADIANCE u1500) ;; Watts per square meter
(define-constant SECONDS_PER_DAY u86400)
(define-constant MIN_CONFIDENCE_SCORE u60)

;; Data Variables
(define-data-var oracle-admin principal CONTRACT_OWNER)
(define-data-var total-stations uint u0)
(define-data-var emergency-mode bool false)
(define-data-var last-update-block uint u0)

;; Data Maps
;; Weather station registration and metadata
(define-map weather-stations
    { station-id: (string-ascii 32) }
    {
        owner: principal,
        location: (string-ascii 64),
        latitude: int,
        longitude: int,
        altitude: uint,
        active: bool,
        registration-block: uint
    }
)

;; Daily irradiance readings
(define-map daily-irradiance
    { station-id: (string-ascii 32), date: uint }
    {
        avg-irradiance: uint,
        peak-irradiance: uint,
        total-hours: uint,
        confidence-score: uint,
        data-points: uint,
        recorded-at: uint
    }
)

;; Historical performance baselines
(define-map performance-baselines
    { station-id: (string-ascii 32), month: uint }
    {
        expected-avg-irradiance: uint,
        expected-peak-irradiance: uint,
        historical-data-points: uint,
        last-updated: uint
    }
)

;; Insurance policy thresholds
(define-map insurance-thresholds
    { station-id: (string-ascii 32), policy-id: (string-ascii 32) }
    {
        min-daily-avg: uint,
        min-peak-threshold: uint,
        coverage-amount: uint,
        policy-holder: principal,
        active: bool
    }
)

;; Oracle data providers
(define-map authorized-oracles
    { oracle-address: principal }
    {
        name: (string-ascii 32),
        reputation-score: uint,
        total-submissions: uint,
        active: bool
    }
)

;; Public Functions

;; Register a new weather station
(define-public (register-weather-station 
    (station-id (string-ascii 32))
    (location (string-ascii 64))
    (latitude int)
    (longitude int)
    (altitude uint)
)
    (let (
        (current-stations (var-get total-stations))
    )
        (asserts! (is-none (map-get? weather-stations { station-id: station-id })) ERR_INVALID_DATA)
        (asserts! (and (>= latitude -90000000) (<= latitude 90000000)) ERR_INVALID_DATA)
        (asserts! (and (>= longitude -180000000) (<= longitude 180000000)) ERR_INVALID_DATA)
        (asserts! (<= altitude u8848) ERR_INVALID_DATA)
        
        (map-set weather-stations
            { station-id: station-id }
            {
                owner: tx-sender,
                location: location,
                latitude: latitude,
                longitude: longitude,
                altitude: altitude,
                active: true,
                registration-block: stacks-block-height
            }
        )
        (var-set total-stations (+ current-stations u1))
        (ok station-id)
    )
)

;; Submit daily irradiance data (authorized oracles only)
(define-public (submit-irradiance-data
    (station-id (string-ascii 32))
    (date uint)
    (avg-irradiance uint)
    (peak-irradiance uint)
    (total-hours uint)
    (confidence-score uint)
    (data-points uint)
)
    (let (
        (oracle-info (map-get? authorized-oracles { oracle-address: tx-sender }))
        (station-exists (is-some (map-get? weather-stations { station-id: station-id })))
    )
        (asserts! (is-some oracle-info) ERR_NOT_AUTHORIZED)
        (asserts! station-exists ERR_STATION_NOT_FOUND)
        (asserts! (and (<= avg-irradiance MAX_IRRADIANCE) (>= avg-irradiance MIN_IRRADIANCE)) ERR_INVALID_DATA)
        (asserts! (and (<= peak-irradiance MAX_IRRADIANCE) (>= peak-irradiance avg-irradiance)) ERR_INVALID_DATA)
        (asserts! (and (<= total-hours u24) (> total-hours u0)) ERR_INVALID_DATA)
        (asserts! (>= confidence-score MIN_CONFIDENCE_SCORE) ERR_INVALID_DATA)
        (asserts! (> data-points u0) ERR_INVALID_DATA)
        (asserts! (not (var-get emergency-mode)) ERR_NOT_AUTHORIZED)
        
        ;; Record the irradiance data
        (map-set daily-irradiance
            { station-id: station-id, date: date }
            {
                avg-irradiance: avg-irradiance,
                peak-irradiance: peak-irradiance,
                total-hours: total-hours,
                confidence-score: confidence-score,
                data-points: data-points,
                recorded-at: stacks-block-height
            }
        )
        
        ;; Update oracle statistics
        (match oracle-info
            oracle-data (map-set authorized-oracles
                { oracle-address: tx-sender }
                {
                    name: (get name oracle-data),
                    reputation-score: (get reputation-score oracle-data),
                    total-submissions: (+ (get total-submissions oracle-data) u1),
                    active: (get active oracle-data)
                }
            )
            false
        )
        
        (var-set last-update-block stacks-block-height)
        (ok true)
    )
)

;; Set performance baseline for insurance calculations
(define-public (set-performance-baseline
    (station-id (string-ascii 32))
    (month uint)
    (expected-avg-irradiance uint)
    (expected-peak-irradiance uint)
    (historical-data-points uint)
)
    (let (
        (station-info (map-get? weather-stations { station-id: station-id }))
    )
        (asserts! (is-some station-info) ERR_STATION_NOT_FOUND)
        (asserts! (is-eq (get owner (unwrap-panic station-info)) tx-sender) ERR_NOT_AUTHORIZED)
        (asserts! (and (<= month u12) (> month u0)) ERR_INVALID_DATA)
        (asserts! (<= expected-avg-irradiance MAX_IRRADIANCE) ERR_INVALID_DATA)
        (asserts! (<= expected-peak-irradiance MAX_IRRADIANCE) ERR_INVALID_DATA)
        (asserts! (> historical-data-points u0) ERR_INVALID_DATA)
        
        (map-set performance-baselines
            { station-id: station-id, month: month }
            {
                expected-avg-irradiance: expected-avg-irradiance,
                expected-peak-irradiance: expected-peak-irradiance,
                historical-data-points: historical-data-points,
                last-updated: stacks-block-height
            }
        )
        (ok true)
    )
)

;; Register insurance policy threshold
(define-public (register-insurance-threshold
    (station-id (string-ascii 32))
    (policy-id (string-ascii 32))
    (min-daily-avg uint)
    (min-peak-threshold uint)
    (coverage-amount uint)
)
    (let (
        (station-info (map-get? weather-stations { station-id: station-id }))
    )
        (asserts! (is-some station-info) ERR_STATION_NOT_FOUND)
        (asserts! (is-eq (get owner (unwrap-panic station-info)) tx-sender) ERR_NOT_AUTHORIZED)
        (asserts! (<= min-daily-avg MAX_IRRADIANCE) ERR_INVALID_DATA)
        (asserts! (<= min-peak-threshold MAX_IRRADIANCE) ERR_INVALID_DATA)
        (asserts! (> coverage-amount u0) ERR_INVALID_DATA)
        
        (map-set insurance-thresholds
            { station-id: station-id, policy-id: policy-id }
            {
                min-daily-avg: min-daily-avg,
                min-peak-threshold: min-peak-threshold,
                coverage-amount: coverage-amount,
                policy-holder: tx-sender,
                active: true
            }
        )
        (ok true)
    )
)

;; Admin function to authorize oracle
(define-public (authorize-oracle
    (oracle-address principal)
    (name (string-ascii 32))
)
    (begin
        (asserts! (is-eq tx-sender (var-get oracle-admin)) ERR_NOT_AUTHORIZED)
        (map-set authorized-oracles
            { oracle-address: oracle-address }
            {
                name: name,
                reputation-score: u100,
                total-submissions: u0,
                active: true
            }
        )
        (ok true)
    )
)

;; Read-Only Functions

;; Get weather station information
(define-read-only (get-weather-station (station-id (string-ascii 32)))
    (map-get? weather-stations { station-id: station-id })
)

;; Get daily irradiance data
(define-read-only (get-daily-irradiance (station-id (string-ascii 32)) (date uint))
    (map-get? daily-irradiance { station-id: station-id, date: date })
)

;; Get performance baseline
(define-read-only (get-performance-baseline (station-id (string-ascii 32)) (month uint))
    (map-get? performance-baselines { station-id: station-id, month: month })
)

;; Check if threshold is breached for insurance claim
(define-read-only (check-threshold-breach (station-id (string-ascii 32)) (policy-id (string-ascii 32)) (date uint))
    (let (
        (threshold-data (map-get? insurance-thresholds { station-id: station-id, policy-id: policy-id }))
        (irradiance-data (map-get? daily-irradiance { station-id: station-id, date: date }))
    )
        (match threshold-data
            threshold-info (match irradiance-data
                irradiance-info (or 
                    (< (get avg-irradiance irradiance-info) (get min-daily-avg threshold-info))
                    (< (get peak-irradiance irradiance-info) (get min-peak-threshold threshold-info))
                )
                false
            )
            false
        )
    )
)

;; Get oracle information
(define-read-only (get-oracle-info (oracle-address principal))
    (map-get? authorized-oracles { oracle-address: oracle-address })
)

;; Get total number of registered stations
(define-read-only (get-total-stations)
    (var-get total-stations)
)

;; Get contract statistics
(define-read-only (get-contract-stats)
    {
        total-stations: (var-get total-stations),
        oracle-admin: (var-get oracle-admin),
        emergency-mode: (var-get emergency-mode),
        last-update-block: (var-get last-update-block)
    }
)
