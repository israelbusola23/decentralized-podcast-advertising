;; Revenue Sharing Distributor
;; Distributes advertising revenue between podcasters and platforms, calculates performance-based payouts,
;; manages advertiser payments, tracks conversion metrics, and ensures transparent earnings

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u200))
(define-constant ERR-NOT-FOUND (err u201))
(define-constant ERR-INVALID-PARAMS (err u202))
(define-constant ERR-INSUFFICIENT-FUNDS (err u203))
(define-constant ERR-ALREADY-PROCESSED (err u204))
(define-constant ERR-PAYMENT-FAILED (err u205))

;; Revenue sharing percentages (in basis points)
(define-constant CREATOR-SHARE u7500)  ;; 75%
(define-constant PLATFORM-SHARE u2000) ;; 20%
(define-constant SYSTEM-FEE u500)      ;; 5%

;; Data Variables
(define-data-var next-payment-id uint u1)
(define-data-var next-payout-id uint u1)
(define-data-var total-revenue-processed uint u0)
(define-data-var platform-earnings uint u0)
(define-data-var minimum-payout-threshold uint u1000000) ;; 1 STX minimum payout

;; Data Maps
(define-map advertisers
  { advertiser-id: uint }
  {
    owner: principal,
    company-name: (string-ascii 100),
    total-spent: uint,
    total-campaigns: uint,
    payment-method: (string-ascii 50),
    reputation-score: uint,
    is-active: bool,
    created-at: uint
  }
)

(define-map advertiser-payments
  { payment-id: uint }
  {
    advertiser-id: uint,
    campaign-id: uint,
    amount: uint,
    payment-status: (string-ascii 20),
    transaction-hash: (buff 32),
    processed-at: uint,
    created-at: uint
  }
)

(define-map revenue-distributions
  { payout-id: uint }
  {
    campaign-id: uint,
    total-revenue: uint,
    creator-share: uint,
    platform-share: uint,
    system-fee: uint,
    creator-address: principal,
    performance-bonus: uint,
    distribution-status: (string-ascii 20),
    processed-at: uint
  }
)

(define-map creator-earnings
  { creator: principal }
  {
    total-earned: uint,
    pending-payout: uint,
    last-payout: uint,
    campaigns-completed: uint,
    performance-rating: uint,
    payout-count: uint
  }
)

(define-map conversion-tracking
  { campaign-id: uint }
  {
    total-impressions: uint,
    total-clicks: uint,
    total-conversions: uint,
    conversion-rate: uint,
    revenue-per-conversion: uint,
    last-updated: uint
  }
)

(define-map performance-metrics
  { creator: principal, metric-period: uint }
  {
    impressions: uint,
    engagements: uint,
    conversions: uint,
    revenue-generated: uint,
    performance-score: uint,
    bonus-earned: uint
  }
)

(define-map payout-history
  { creator: principal, payout-date: uint }
  {
    amount: uint,
    campaigns-included: (list 20 uint),
    performance-bonus: uint,
    transaction-id: (buff 32),
    status: (string-ascii 20)
  }
)

;; Private Functions
(define-private (calculate-performance-bonus (conversions uint) (revenue uint) (engagement-rate uint))
  (let (
    (conversion-bonus (/ (* conversions u100) u10))  ;; 10% bonus per conversion
    (revenue-bonus (/ revenue u100))                 ;; 1% of revenue as bonus
    (engagement-bonus (/ (* engagement-rate u50) u100)) ;; Engagement rate bonus
  )
    (+ conversion-bonus revenue-bonus engagement-bonus)
  )
)

(define-private (calculate-revenue-shares (total-revenue uint) (performance-bonus uint))
  (let (
    (creator-base-share (/ (* total-revenue CREATOR-SHARE) u10000))
    (platform-base-share (/ (* total-revenue PLATFORM-SHARE) u10000))
    (system-base-fee (/ (* total-revenue SYSTEM-FEE) u10000))
    (creator-total (+ creator-base-share performance-bonus))
  )
    {
      creator-share: creator-total,
      platform-share: platform-base-share,
      system-fee: system-base-fee,
      performance-bonus: performance-bonus
    }
  )
)

(define-private (update-creator-earnings (creator principal) (amount uint) (bonus uint))
  (let (
    (current-earnings (default-to 
      { total-earned: u0, pending-payout: u0, last-payout: u0, campaigns-completed: u0, performance-rating: u50, payout-count: u0 }
      (map-get? creator-earnings { creator: creator })
    ))
    (new-total (+ (get total-earned current-earnings) amount))
    (new-pending (+ (get pending-payout current-earnings) amount))
  )
    (map-set creator-earnings
      { creator: creator }
      {
        total-earned: new-total,
        pending-payout: new-pending,
        last-payout: (get last-payout current-earnings),
        campaigns-completed: (+ (get campaigns-completed current-earnings) u1),
        performance-rating: (+ (get performance-rating current-earnings) (/ bonus u1000)),
        payout-count: (get payout-count current-earnings)
      }
    )
    true
  )
)

;; Public Functions
(define-public (register-advertiser (company-name (string-ascii 100)) (payment-method (string-ascii 50)))
  (let (
    (advertiser-id (var-get next-payment-id))
  )
    (asserts! (> (len company-name) u0) ERR-INVALID-PARAMS)
    (asserts! (> (len payment-method) u0) ERR-INVALID-PARAMS)
    
    (map-set advertisers
      { advertiser-id: advertiser-id }
      {
        owner: tx-sender,
        company-name: company-name,
        total-spent: u0,
        total-campaigns: u0,
        payment-method: payment-method,
        reputation-score: u50,
        is-active: true,
        created-at: burn-block-height
      }
    )
    (var-set next-payment-id (+ advertiser-id u1))
    (ok advertiser-id)
  )
)

(define-public (process-payment (advertiser-id uint) (campaign-id uint) (amount uint))
  (let (
    (advertiser (unwrap! (map-get? advertisers { advertiser-id: advertiser-id }) ERR-NOT-FOUND))
    (payment-id (var-get next-payment-id))
  )
    (asserts! (is-eq tx-sender (get owner advertiser)) ERR-UNAUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-PARAMS)
    (asserts! (get is-active advertiser) ERR-INVALID-PARAMS)
    
    ;; Transfer payment from advertiser to contract
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Record payment
    (map-set advertiser-payments
      { payment-id: payment-id }
      {
        advertiser-id: advertiser-id,
        campaign-id: campaign-id,
        amount: amount,
        payment-status: "completed",
        transaction-hash: 0x00, ;; Would store actual transaction hash
        processed-at: burn-block-height,
        created-at: burn-block-height
      }
    )
    
    ;; Update advertiser totals
    (map-set advertisers
      { advertiser-id: advertiser-id }
      (merge advertiser {
        total-spent: (+ (get total-spent advertiser) amount),
        total-campaigns: (+ (get total-campaigns advertiser) u1)
      })
    )
    
    (var-set next-payment-id (+ payment-id u1))
    (var-set total-revenue-processed (+ (var-get total-revenue-processed) amount))
    (ok payment-id)
  )
)

(define-public (distribute-revenue (campaign-id uint) (creator-address principal) (total-revenue uint) (conversions uint) (engagement-rate uint))
  (let (
    (payout-id (var-get next-payout-id))
    (performance-bonus (calculate-performance-bonus conversions total-revenue engagement-rate))
    (revenue-breakdown (calculate-revenue-shares total-revenue performance-bonus))
  )
    (asserts! (> total-revenue u0) ERR-INVALID-PARAMS)
    (asserts! (> conversions u0) ERR-INVALID-PARAMS)
    
    ;; Record revenue distribution
    (map-set revenue-distributions
      { payout-id: payout-id }
      {
        campaign-id: campaign-id,
        total-revenue: total-revenue,
        creator-share: (get creator-share revenue-breakdown),
        platform-share: (get platform-share revenue-breakdown),
        system-fee: (get system-fee revenue-breakdown),
        creator-address: creator-address,
        performance-bonus: (get performance-bonus revenue-breakdown),
        distribution-status: "pending",
        processed-at: u0
      }
    )
    
    ;; Update creator earnings
    (update-creator-earnings creator-address (get creator-share revenue-breakdown) (get performance-bonus revenue-breakdown))
    
    ;; Update platform earnings
    (var-set platform-earnings (+ (var-get platform-earnings) (get platform-share revenue-breakdown)))
    
    ;; Track conversion metrics
    (map-set conversion-tracking
      { campaign-id: campaign-id }
      {
        total-impressions: u0, ;; Would be updated from analytics
        total-clicks: u0,
        total-conversions: conversions,
        conversion-rate: engagement-rate,
        revenue-per-conversion: (/ total-revenue conversions),
        last-updated: burn-block-height
      }
    )
    
    (var-set next-payout-id (+ payout-id u1))
    (ok payout-id)
  )
)

(define-public (track-conversions (campaign-id uint) (impressions uint) (clicks uint) (conversions uint))
  (let (
    (existing-tracking (map-get? conversion-tracking { campaign-id: campaign-id }))
    (conversion-rate (if (> impressions u0) (/ (* conversions u10000) impressions) u0))
  )
    (asserts! (> impressions u0) ERR-INVALID-PARAMS)
    
    (map-set conversion-tracking
      { campaign-id: campaign-id }
      {
        total-impressions: impressions,
        total-clicks: clicks,
        total-conversions: conversions,
        conversion-rate: conversion-rate,
        revenue-per-conversion: u0, ;; Will be calculated separately
        last-updated: burn-block-height
      }
    )
    (ok true)
  )
)

(define-public (calculate-payouts (creator principal))
  (let (
    (earnings (unwrap! (map-get? creator-earnings { creator: creator }) ERR-NOT-FOUND))
    (pending-amount (get pending-payout earnings))
  )
    (asserts! (>= pending-amount (var-get minimum-payout-threshold)) ERR-INSUFFICIENT-FUNDS)
    (asserts! (> pending-amount u0) ERR-INVALID-PARAMS)
    
    ;; Process payout
    (try! (as-contract (stx-transfer? pending-amount tx-sender creator)))
    
    ;; Update creator earnings record
    (map-set creator-earnings
      { creator: creator }
      (merge earnings {
        pending-payout: u0,
        last-payout: pending-amount,
        payout-count: (+ (get payout-count earnings) u1)
      })
    )
    
    ;; Record payout history
    (map-set payout-history
      { creator: creator, payout-date: burn-block-height }
      {
        amount: pending-amount,
        campaigns-included: (list),
        performance-bonus: u0,
        transaction-id: 0x00,
        status: "completed"
      }
    )
    
    (ok {
      amount: pending-amount,
      creator: creator,
      processed-at: burn-block-height
    })
  )
)

(define-public (update-performance-metrics (creator principal) (impressions uint) (engagements uint) (conversions uint) (revenue uint))
  (let (
    (performance-score (+ 
                         (/ impressions u1000)        ;; Base score from impressions
                         (/ (* engagements u5) u10)    ;; Engagement multiplier
                         (* conversions u10)           ;; Conversion bonus
                       ))
    (bonus-earned (calculate-performance-bonus conversions revenue (/ (* engagements u100) impressions)))
  )
    (asserts! (> impressions u0) ERR-INVALID-PARAMS)
    
    (map-set performance-metrics
      { creator: creator, metric-period: burn-block-height }
      {
        impressions: impressions,
        engagements: engagements,
        conversions: conversions,
        revenue-generated: revenue,
        performance-score: performance-score,
        bonus-earned: bonus-earned
      }
    )
    (ok performance-score)
  )
)

;; Read-only functions
(define-read-only (get-advertiser (advertiser-id uint))
  (map-get? advertisers { advertiser-id: advertiser-id })
)

(define-read-only (get-payment (payment-id uint))
  (map-get? advertiser-payments { payment-id: payment-id })
)

(define-read-only (get-revenue-distribution (payout-id uint))
  (map-get? revenue-distributions { payout-id: payout-id })
)

(define-read-only (get-creator-earnings (creator principal))
  (map-get? creator-earnings { creator: creator })
)

(define-read-only (get-conversion-tracking (campaign-id uint))
  (map-get? conversion-tracking { campaign-id: campaign-id })
)

(define-read-only (get-performance-metrics (creator principal) (metric-period uint))
  (map-get? performance-metrics { creator: creator, metric-period: metric-period })
)

(define-read-only (get-payout-history (creator principal) (payout-date uint))
  (map-get? payout-history { creator: creator, payout-date: payout-date })
)

(define-read-only (get-platform-stats)
  {
    total-revenue-processed: (var-get total-revenue-processed),
    platform-earnings: (var-get platform-earnings),
    minimum-payout-threshold: (var-get minimum-payout-threshold)
  }
)

