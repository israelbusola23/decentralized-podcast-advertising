;; Audience Analytics Engine
;; Analyzes podcast listener demographics and engagement, matches advertisers with target audiences,
;; optimizes ad placement timing, tracks campaign performance, and ensures advertiser ROI

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-INVALID-PARAMS (err u102))
(define-constant ERR-ALREADY-EXISTS (err u103))
(define-constant ERR-INSUFFICIENT-ENGAGEMENT (err u104))

;; Data Variables
(define-data-var next-podcast-id uint u1)
(define-data-var next-advertiser-id uint u1)
(define-data-var next-campaign-id uint u1)
(define-data-var platform-fee-rate uint u250) ;; 2.5% in basis points

;; Data Maps
(define-map podcasts 
  { podcast-id: uint }
  { 
    owner: principal,
    name: (string-ascii 100),
    category: (string-ascii 50),
    total-listeners: uint,
    engagement-score: uint,
    avg-listen-duration: uint,
    created-at: uint,
    is-active: bool
  }
)

(define-map listener-demographics
  { podcast-id: uint, demographic-hash: (buff 32) }
  {
    age-range: (string-ascii 20),
    location: (string-ascii 50),
    interests: (list 10 (string-ascii 30)),
    engagement-level: uint,
    listen-frequency: uint,
    timestamp: uint
  }
)

(define-map advertisers
  { advertiser-id: uint }
  {
    owner: principal,
    company-name: (string-ascii 100),
    target-demographics: (list 10 (string-ascii 50)),
    budget-allocated: uint,
    budget-remaining: uint,
    campaigns-count: uint,
    reputation-score: uint,
    created-at: uint
  }
)

(define-map ad-campaigns
  { campaign-id: uint }
  {
    advertiser-id: uint,
    podcast-id: uint,
    budget: uint,
    cost-per-impression: uint,
    target-impressions: uint,
    actual-impressions: uint,
    engagement-count: uint,
    conversion-count: uint,
    start-time: uint,
    end-time: uint,
    status: (string-ascii 20)
  }
)

(define-map engagement-metrics
  { campaign-id: uint, metric-period: uint }
  {
    impressions: uint,
    clicks: uint,
    conversions: uint,
    listen-through-rate: uint,
    skip-rate: uint,
    roi-score: uint,
    updated-at: uint
  }
)

(define-map advertiser-matches
  { podcast-id: uint, advertiser-id: uint }
  {
    compatibility-score: uint,
    estimated-ctr: uint,
    estimated-conversion-rate: uint,
    recommended-budget: uint,
    match-timestamp: uint
  }
)

;; Private Functions
(define-private (calculate-engagement-score (total-listeners uint) (avg-duration uint) (frequency uint))
  (let (
    (base-score (* total-listeners u10))
    (duration-bonus (/ (* avg-duration u5) u60))
    (frequency-bonus (* frequency u20))
  )
    (+ base-score duration-bonus frequency-bonus)
  )
)

(define-private (calculate-compatibility-score (podcast-category (string-ascii 50)) (target-demos (list 10 (string-ascii 50))))
  ;; Simplified compatibility calculation - in practice would use more sophisticated matching
  (if (is-some (index-of target-demos podcast-category))
    u85
    u45
  )
)

(define-private (update-roi-metrics (campaign-id uint) (new-conversions uint))
  (let (
    (campaign (unwrap! (map-get? ad-campaigns { campaign-id: campaign-id }) false))
    (cost-per-conversion (/ (get budget campaign) (if (> new-conversions u0) new-conversions u1)))
    (roi-score (if (> new-conversions u0) 
                  (/ u10000 cost-per-conversion) ;; Higher conversions = better ROI
                  u0))
  )
    (map-set engagement-metrics
      { campaign-id: campaign-id, metric-period: burn-block-height }
      {
        impressions: (get actual-impressions campaign),
        clicks: (get engagement-count campaign),
        conversions: new-conversions,
        listen-through-rate: u75, ;; Simplified - would calculate from actual data
        skip-rate: u25,
        roi-score: roi-score,
        updated-at: burn-block-height
      }
    )
    true
  )
)

;; Public Functions
(define-public (register-podcast (name (string-ascii 100)) (category (string-ascii 50)))
  (let (
    (podcast-id (var-get next-podcast-id))
  )
    (asserts! (> (len name) u0) ERR-INVALID-PARAMS)
    (asserts! (> (len category) u0) ERR-INVALID-PARAMS)
    
    (map-set podcasts 
      { podcast-id: podcast-id }
      {
        owner: tx-sender,
        name: name,
        category: category,
        total-listeners: u0,
        engagement-score: u0,
        avg-listen-duration: u0,
        created-at: burn-block-height,
        is-active: true
      }
    )
    (var-set next-podcast-id (+ podcast-id u1))
    (ok podcast-id)
  )
)

(define-public (submit-listener-data 
    (podcast-id uint) 
    (demographic-hash (buff 32))
    (age-range (string-ascii 20))
    (location (string-ascii 50))
    (interests (list 10 (string-ascii 30)))
    (engagement-level uint)
    (listen-frequency uint)
  )
  (let (
    (podcast (unwrap! (map-get? podcasts { podcast-id: podcast-id }) ERR-NOT-FOUND))
  )
    (asserts! (get is-active podcast) ERR-INVALID-PARAMS)
    (asserts! (> engagement-level u0) ERR-INVALID-PARAMS)
    (asserts! (<= engagement-level u100) ERR-INVALID-PARAMS)
    
    ;; Store anonymous demographic data
    (map-set listener-demographics
      { podcast-id: podcast-id, demographic-hash: demographic-hash }
      {
        age-range: age-range,
        location: location,
        interests: interests,
        engagement-level: engagement-level,
        listen-frequency: listen-frequency,
        timestamp: burn-block-height
      }
    )
    
    ;; Update podcast metrics
    (let (
      (new-total-listeners (+ (get total-listeners podcast) u1))
      (new-engagement-score (calculate-engagement-score 
                              new-total-listeners 
                              engagement-level 
                              listen-frequency))
    )
      (map-set podcasts 
        { podcast-id: podcast-id }
        (merge podcast {
          total-listeners: new-total-listeners,
          engagement-score: new-engagement-score,
          avg-listen-duration: (/ (+ (* (get avg-listen-duration podcast) (get total-listeners podcast)) engagement-level) new-total-listeners)
        })
      )
    )
    (ok true)
  )
)

(define-public (register-advertiser (company-name (string-ascii 100)) (target-demographics (list 10 (string-ascii 50))) (budget uint))
  (let (
    (advertiser-id (var-get next-advertiser-id))
  )
    (asserts! (> (len company-name) u0) ERR-INVALID-PARAMS)
    (asserts! (> budget u0) ERR-INVALID-PARAMS)
    (asserts! (> (len target-demographics) u0) ERR-INVALID-PARAMS)
    
    (map-set advertisers 
      { advertiser-id: advertiser-id }
      {
        owner: tx-sender,
        company-name: company-name,
        target-demographics: target-demographics,
        budget-allocated: budget,
        budget-remaining: budget,
        campaigns-count: u0,
        reputation-score: u50, ;; Start with neutral reputation
        created-at: burn-block-height
      }
    )
    (var-set next-advertiser-id (+ advertiser-id u1))
    (ok advertiser-id)
  )
)

(define-public (match-advertiser (podcast-id uint) (advertiser-id uint))
  (let (
    (podcast (unwrap! (map-get? podcasts { podcast-id: podcast-id }) ERR-NOT-FOUND))
    (advertiser (unwrap! (map-get? advertisers { advertiser-id: advertiser-id }) ERR-NOT-FOUND))
    (compatibility-score (calculate-compatibility-score 
                           (get category podcast) 
                           (get target-demographics advertiser)))
    (estimated-ctr (/ compatibility-score u10)) ;; Simplified CTR estimation
    (estimated-conversion-rate (/ compatibility-score u20))
    (recommended-budget (/ (* (get engagement-score podcast) u1000) u100))
  )
    (asserts! (get is-active podcast) ERR-INVALID-PARAMS)
    (asserts! (> (get budget-remaining advertiser) u0) ERR-INVALID-PARAMS)
    
    (map-set advertiser-matches
      { podcast-id: podcast-id, advertiser-id: advertiser-id }
      {
        compatibility-score: compatibility-score,
        estimated-ctr: estimated-ctr,
        estimated-conversion-rate: estimated-conversion-rate,
        recommended-budget: recommended-budget,
        match-timestamp: burn-block-height
      }
    )
    (ok {
      compatibility-score: compatibility-score,
      estimated-ctr: estimated-ctr,
      estimated-conversion-rate: estimated-conversion-rate,
      recommended-budget: recommended-budget
    })
  )
)

(define-public (track-engagement (campaign-id uint) (impressions uint) (engagements uint))
  (let (
    (campaign (unwrap! (map-get? ad-campaigns { campaign-id: campaign-id }) ERR-NOT-FOUND))
  )
    (asserts! (> impressions u0) ERR-INVALID-PARAMS)
    
    ;; Update campaign metrics
    (map-set ad-campaigns
      { campaign-id: campaign-id }
      (merge campaign {
        actual-impressions: (+ (get actual-impressions campaign) impressions),
        engagement-count: (+ (get engagement-count campaign) engagements)
      })
    )
    
    ;; Store detailed engagement metrics
    (map-set engagement-metrics
      { campaign-id: campaign-id, metric-period: burn-block-height }
      {
        impressions: impressions,
        clicks: engagements,
        conversions: u0, ;; Will be updated when conversions are tracked
        listen-through-rate: (if (> impressions u0) (/ (* engagements u100) impressions) u0),
        skip-rate: (if (> impressions u0) (/ (* (- impressions engagements) u100) impressions) u0),
        roi-score: u0, ;; Will be calculated when conversions are available
        updated-at: burn-block-height
      }
    )
    (ok true)
  )
)

(define-public (calculate-roi (campaign-id uint) (conversions uint))
  (let (
    (campaign (unwrap! (map-get? ad-campaigns { campaign-id: campaign-id }) ERR-NOT-FOUND))
    (advertiser (unwrap! (map-get? advertisers { advertiser-id: (get advertiser-id campaign) }) ERR-NOT-FOUND))
  )
    (asserts! (or (is-eq tx-sender (get owner advertiser)) (is-eq tx-sender CONTRACT-OWNER)) ERR-UNAUTHORIZED)
    
    ;; Update conversion count in campaign
    (map-set ad-campaigns
      { campaign-id: campaign-id }
      (merge campaign { conversion-count: (+ (get conversion-count campaign) conversions) })
    )
    
    ;; Update ROI metrics
    (update-roi-metrics campaign-id (+ (get conversion-count campaign) conversions))
    
    ;; Calculate and return ROI data
    (let (
      (total-spent (get budget campaign))
      (total-conversions (+ (get conversion-count campaign) conversions))
      (roi-percentage (if (> total-conversions u0)
                        (/ (* total-conversions u10000) total-spent) ;; ROI as percentage
                        u0))
    )
      (ok {
        total-spent: total-spent,
        total-conversions: total-conversions,
        roi-percentage: roi-percentage,
        cost-per-conversion: (if (> total-conversions u0) (/ total-spent total-conversions) u0)
      })
    )
  )
)

;; Read-only functions
(define-read-only (get-podcast (podcast-id uint))
  (map-get? podcasts { podcast-id: podcast-id })
)

(define-read-only (get-advertiser (advertiser-id uint))
  (map-get? advertisers { advertiser-id: advertiser-id })
)

(define-read-only (get-campaign (campaign-id uint))
  (map-get? ad-campaigns { campaign-id: campaign-id })
)

(define-read-only (get-advertiser-match (podcast-id uint) (advertiser-id uint))
  (map-get? advertiser-matches { podcast-id: podcast-id, advertiser-id: advertiser-id })
)

(define-read-only (get-engagement-metrics (campaign-id uint) (metric-period uint))
  (map-get? engagement-metrics { campaign-id: campaign-id, metric-period: metric-period })
)

