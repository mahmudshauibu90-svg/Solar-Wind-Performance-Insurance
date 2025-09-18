;; Wind Speed Monitor Contract
;; Monitors wind speed data and correlates turbine performance for wind farm insurance
;; Provides threshold-based alerts for insurance triggers

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u201))
(define-constant ERR_INVALID_DATA (err u202))
(define-constant ERR_TURBINE_NOT_FOUND (err u203))
(define-constant ERR_INVALID_WIND_SPEED (err u204))
(define-constant ERR_MAINTENANCE_MODE (err u205))
(define-constant MIN_WIND_SPEED u0) ;; m/s * 100 (for precision)
(define-constant MAX_WIND_SPEED u15000) ;; 150 m/s * 100 (extreme hurricane speed)
(define-constant CUT_IN_SPEED u300) ;; 3 m/s * 100 (typical turbine cut-in speed)
(define-constant CUT_OUT_SPEED u2500) ;; 25 m/s * 100 (typical turbine cut-out speed)
(define-constant RATED_SPEED u1200) ;; 12 m/s * 100 (typical rated wind speed)
(define-constant MIN_CONFIDENCE_LEVEL u70)
(define-constant SECONDS_PER_HOUR u3600)

;; Data Variables
(define-data-var contract-admin principal CONTRACT_OWNER)
(define-data-var total-turbines uint u0)
(define-data-var maintenance-mode bool false)
(define-data-var last-monitoring-block uint u0)
(define-data-var emergency-shutdown bool false)

;; Data Maps
;; Wind turbine registration and specifications
(define-map wind-turbines
    { turbine-id: (string-ascii 32) }
    {
        owner: principal,
        farm-location: (string-ascii 64),
        latitude: int,
        longitude: int,
        hub-height: uint,
        rotor-diameter: uint,
        rated-power: uint, ;; in kW
        cut-in-speed: uint,
        cut-out-speed: uint,
        rated-wind-speed: uint,
        active: bool,
        installation-date: uint
    }
)

;; Hourly wind measurements
(define-map wind-measurements
    { turbine-id: (string-ascii 32), timestamp: uint }
    {
        avg-wind-speed: uint, ;; m/s * 100
        max-wind-speed: uint, ;; m/s * 100
        min-wind-speed: uint, ;; m/s * 100
        wind-direction: uint, ;; degrees
        turbulence-intensity: uint, ;; percentage * 100
        confidence-level: uint, ;; percentage
        power-output: uint, ;; kW
        recorded-by: principal
    }
)

;; Daily wind farm performance summary
(define-map daily-performance
    { farm-id: (string-ascii 32), date: uint }
    {
        avg-wind-speed: uint,
        total-power-generated: uint,
        expected-power: uint,
        efficiency-ratio: uint, ;; percentage * 100
        operational-hours: uint,
        turbines-count: uint,
        weather-downtime: uint ;; hours
    }
)

;; Wind farm insurance policies
(define-map insurance-policies
    { farm-id: (string-ascii 32), policy-id: (string-ascii 32) }
    {
        policy-holder: principal,
        min-wind-threshold: uint,
        max-wind-threshold: uint,
        min-efficiency-ratio: uint,
        coverage-amount: uint,
        premium-paid: uint,
        policy-start: uint,
        policy-end: uint,
        active: bool
    }
)

;; Authorized weather data providers
(define-map authorized-weather-providers
    { provider-address: principal }
    {
        name: (string-ascii 32),
        reliability-score: uint,
        total-reports: uint,
        accurate-reports: uint,
        active: bool
    }
)

;; Wind performance correlation data
(define-map performance-curves
    { turbine-id: (string-ascii 32), wind-speed-range: uint }
    {
        expected-power: uint,
        actual-power-avg: uint,
        data-points: uint,
        last-updated: uint
    }
)

;; Public Functions

;; Register a new wind turbine
(define-public (register-wind-turbine
    (turbine-id (string-ascii 32))
    (farm-location (string-ascii 64))
    (latitude int)
    (longitude int)
    (hub-height uint)
    (rotor-diameter uint)
    (rated-power uint)
    (cut-in-speed uint)
    (cut-out-speed uint)
    (rated-wind-speed uint)
)
    (let (
        (current-turbines (var-get total-turbines))
    )
        (asserts! (is-none (map-get? wind-turbines { turbine-id: turbine-id })) ERR_INVALID_DATA)
        (asserts! (and (>= latitude -90000000) (<= latitude 90000000)) ERR_INVALID_DATA)
        (asserts! (and (>= longitude -180000000) (<= longitude 180000000)) ERR_INVALID_DATA)
        (asserts! (and (>= hub-height u50) (<= hub-height u300)) ERR_INVALID_DATA) ;; 50-300 meters
        (asserts! (and (>= rotor-diameter u50) (<= rotor-diameter u200)) ERR_INVALID_DATA) ;; 50-200 meters
        (asserts! (and (>= rated-power u500) (<= rated-power u15000)) ERR_INVALID_DATA) ;; 0.5-15 MW
        (asserts! (< cut-in-speed rated-wind-speed) ERR_INVALID_DATA)
        (asserts! (> cut-out-speed rated-wind-speed) ERR_INVALID_DATA)
        
        (map-set wind-turbines
            { turbine-id: turbine-id }
            {
                owner: tx-sender,
                farm-location: farm-location,
                latitude: latitude,
                longitude: longitude,
                hub-height: hub-height,
                rotor-diameter: rotor-diameter,
                rated-power: rated-power,
                cut-in-speed: cut-in-speed,
                cut-out-speed: cut-out-speed,
                rated-wind-speed: rated-wind-speed,
                active: true,
                installation-date: stacks-block-height
            }
        )
        (var-set total-turbines (+ current-turbines u1))
        (ok turbine-id)
    )
)

;; Submit wind measurement data (authorized providers only)
(define-public (submit-wind-data
    (turbine-id (string-ascii 32))
    (timestamp uint)
    (avg-wind-speed uint)
    (max-wind-speed uint)
    (min-wind-speed uint)
    (wind-direction uint)
    (turbulence-intensity uint)
    (power-output uint)
)
    (let (
        (provider-info (map-get? authorized-weather-providers { provider-address: tx-sender }))
        (turbine-exists (is-some (map-get? wind-turbines { turbine-id: turbine-id })))
        (turbine-data (unwrap! (map-get? wind-turbines { turbine-id: turbine-id }) ERR_TURBINE_NOT_FOUND))
    )
        (asserts! (is-some provider-info) ERR_NOT_AUTHORIZED)
        (asserts! turbine-exists ERR_TURBINE_NOT_FOUND)
        (asserts! (and (<= avg-wind-speed MAX_WIND_SPEED) (>= avg-wind-speed MIN_WIND_SPEED)) ERR_INVALID_WIND_SPEED)
        (asserts! (and (<= max-wind-speed MAX_WIND_SPEED) (>= max-wind-speed avg-wind-speed)) ERR_INVALID_DATA)
        (asserts! (and (<= min-wind-speed avg-wind-speed) (>= min-wind-speed MIN_WIND_SPEED)) ERR_INVALID_DATA)
        (asserts! (< wind-direction u360) ERR_INVALID_DATA)
        (asserts! (<= turbulence-intensity u5000) ERR_INVALID_DATA) ;; Max 50% turbulence
        (asserts! (<= power-output (get rated-power turbine-data)) ERR_INVALID_DATA)
        (asserts! (not (var-get maintenance-mode)) ERR_MAINTENANCE_MODE)
        
        (map-set wind-measurements
            { turbine-id: turbine-id, timestamp: timestamp }
            {
                avg-wind-speed: avg-wind-speed,
                max-wind-speed: max-wind-speed,
                min-wind-speed: min-wind-speed,
                wind-direction: wind-direction,
                turbulence-intensity: turbulence-intensity,
                confidence-level: (get reliability-score (unwrap-panic provider-info)),
                power-output: power-output,
                recorded-by: tx-sender
            }
        )
        
        ;; Update provider statistics
        (match provider-info
            provider-data (map-set authorized-weather-providers
                { provider-address: tx-sender }
                {
                    name: (get name provider-data),
                    reliability-score: (get reliability-score provider-data),
                    total-reports: (+ (get total-reports provider-data) u1),
                    accurate-reports: (get accurate-reports provider-data),
                    active: (get active provider-data)
                }
            )
            false
        )
        
        (var-set last-monitoring-block stacks-block-height)
        (ok true)
    )
)

;; Create insurance policy for wind farm
(define-public (create-insurance-policy
    (farm-id (string-ascii 32))
    (policy-id (string-ascii 32))
    (min-wind-threshold uint)
    (max-wind-threshold uint)
    (min-efficiency-ratio uint)
    (coverage-amount uint)
    (premium-paid uint)
    (policy-duration uint)
)
    (begin
        (asserts! (is-none (map-get? insurance-policies { farm-id: farm-id, policy-id: policy-id })) ERR_INVALID_DATA)
        (asserts! (< min-wind-threshold max-wind-threshold) ERR_INVALID_DATA)
        (asserts! (<= min-efficiency-ratio u10000) ERR_INVALID_DATA) ;; Max 100%
        (asserts! (> coverage-amount u0) ERR_INVALID_DATA)
        (asserts! (> premium-paid u0) ERR_INVALID_DATA)
        (asserts! (> policy-duration u0) ERR_INVALID_DATA)
        
        (map-set insurance-policies
            { farm-id: farm-id, policy-id: policy-id }
            {
                policy-holder: tx-sender,
                min-wind-threshold: min-wind-threshold,
                max-wind-threshold: max-wind-threshold,
                min-efficiency-ratio: min-efficiency-ratio,
                coverage-amount: coverage-amount,
                premium-paid: premium-paid,
                policy-start: stacks-block-height,
                policy-end: (+ stacks-block-height policy-duration),
                active: true
            }
        )
        (ok true)
    )
)

;; Update daily farm performance summary
(define-public (update-daily-performance
    (farm-id (string-ascii 32))
    (date uint)
    (avg-wind-speed uint)
    (total-power-generated uint)
    (expected-power uint)
    (operational-hours uint)
    (turbines-count uint)
    (weather-downtime uint)
)
    (let (
        (efficiency-ratio (if (> expected-power u0) 
                            (/ (* total-power-generated u10000) expected-power) 
                            u0))
    )
        (asserts! (<= avg-wind-speed MAX_WIND_SPEED) ERR_INVALID_WIND_SPEED)
        (asserts! (<= operational-hours u24) ERR_INVALID_DATA)
        (asserts! (> turbines-count u0) ERR_INVALID_DATA)
        (asserts! (<= weather-downtime u24) ERR_INVALID_DATA)
        
        (map-set daily-performance
            { farm-id: farm-id, date: date }
            {
                avg-wind-speed: avg-wind-speed,
                total-power-generated: total-power-generated,
                expected-power: expected-power,
                efficiency-ratio: efficiency-ratio,
                operational-hours: operational-hours,
                turbines-count: turbines-count,
                weather-downtime: weather-downtime
            }
        )
        (ok true)
    )
)

;; Admin function to authorize weather provider
(define-public (authorize-weather-provider
    (provider-address principal)
    (name (string-ascii 32))
)
    (begin
        (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_NOT_AUTHORIZED)
        (map-set authorized-weather-providers
            { provider-address: provider-address }
            {
                name: name,
                reliability-score: u85,
                total-reports: u0,
                accurate-reports: u0,
                active: true
            }
        )
        (ok true)
    )
)

;; Read-Only Functions

;; Get wind turbine information
(define-read-only (get-wind-turbine (turbine-id (string-ascii 32)))
    (map-get? wind-turbines { turbine-id: turbine-id })
)

;; Get wind measurement data
(define-read-only (get-wind-measurement (turbine-id (string-ascii 32)) (timestamp uint))
    (map-get? wind-measurements { turbine-id: turbine-id, timestamp: timestamp })
)

;; Get daily performance data
(define-read-only (get-daily-performance (farm-id (string-ascii 32)) (date uint))
    (map-get? daily-performance { farm-id: farm-id, date: date })
)

;; Get insurance policy details
(define-read-only (get-insurance-policy (farm-id (string-ascii 32)) (policy-id (string-ascii 32)))
    (map-get? insurance-policies { farm-id: farm-id, policy-id: policy-id })
)

;; Check if insurance claim conditions are met
(define-read-only (check-claim-conditions (farm-id (string-ascii 32)) (policy-id (string-ascii 32)) (date uint))
    (let (
        (policy-data (map-get? insurance-policies { farm-id: farm-id, policy-id: policy-id }))
        (performance-data (map-get? daily-performance { farm-id: farm-id, date: date }))
    )
        (match policy-data
            policy-info (match performance-data
                perf-info (and (get active policy-info)
                               (>= stacks-block-height (get policy-start policy-info))
                               (<= stacks-block-height (get policy-end policy-info))
                               (or (< (get avg-wind-speed perf-info) (get min-wind-threshold policy-info))
                                   (> (get avg-wind-speed perf-info) (get max-wind-threshold policy-info))
                                   (< (get efficiency-ratio perf-info) (get min-efficiency-ratio policy-info))))
                false
            )
            false
        )
    )
)

;; Get weather provider information
(define-read-only (get-weather-provider (provider-address principal))
    (map-get? authorized-weather-providers { provider-address: provider-address })
)

;; Get total registered turbines
(define-read-only (get-total-turbines)
    (var-get total-turbines)
)

;; Calculate expected power output based on wind speed
(define-read-only (calculate-expected-power (turbine-id (string-ascii 32)) (wind-speed uint))
    (let (
        (turbine-data (map-get? wind-turbines { turbine-id: turbine-id }))
    )
        (match turbine-data
            turbine-info (let (
                (rated-power (get rated-power turbine-info))
                (cut-in (get cut-in-speed turbine-info))
                (cut-out (get cut-out-speed turbine-info))
                (rated-speed (get rated-wind-speed turbine-info))
            )
                (if (< wind-speed cut-in) u0
                    (if (> wind-speed cut-out) u0
                        (if (>= wind-speed rated-speed) rated-power
                            ;; Linear approximation between cut-in and rated speed
                            (/ (* rated-power (- wind-speed cut-in)) (- rated-speed cut-in))
                        )
                    )
                )
            )
            u0
        )
    )
)

;; Get contract statistics
(define-read-only (get-contract-stats)
    {
        total-turbines: (var-get total-turbines),
        contract-admin: (var-get contract-admin),
        maintenance-mode: (var-get maintenance-mode),
        last-monitoring-block: (var-get last-monitoring-block),
        emergency-shutdown: (var-get emergency-shutdown)
    }
)
