;; Story NFT with branching logic contract
(define-non-fungible-token story-nft uint)

(define-data-var last-token-id uint u0)
(define-data-var contract-owner principal tx-sender)

(define-map token-uri uint (string-ascii 256))
(define-map story-chapters uint {
    title: (string-ascii 100),
    content: (string-ascii 500),
    choice-a: (string-ascii 200),
    choice-b: (string-ascii 200),
    choice-a-votes: uint,
    choice-b-votes: uint,
    next-chapter-a: (optional uint),
    next-chapter-b: (optional uint),
    is-final: bool
})

(define-map token-story-progress uint {
    current-chapter: uint,
    story-path: (list 20 uint),
    completed: bool
})

(define-map chapter-voters {chapter-id: uint, voter: principal} bool)
(define-map token-owners uint principal)

(define-constant err-owner-only (err u100))
(define-constant err-not-token-owner (err u101))
(define-constant err-token-not-found (err u102))
(define-constant err-chapter-not-found (err u103))
(define-constant err-already-voted (err u104))
(define-constant err-invalid-choice (err u105))
(define-constant err-story-completed (err u106))
(define-constant err-unauthorized (err u107))

(define-public (get-last-token-id)
    (ok (var-get last-token-id)))

(define-public (get-token-uri (token-id uint))
    (ok (map-get? token-uri token-id)))

(define-public (get-owner (token-id uint))
    (ok (nft-get-owner? story-nft token-id)))

(define-public (transfer (token-id uint) (sender principal) (recipient principal))
    (begin
        (asserts! (is-eq tx-sender sender) err-unauthorized)
        (asserts! (is-some (nft-get-owner? story-nft token-id)) err-token-not-found)
        (nft-transfer? story-nft token-id sender recipient)))

(define-public (mint-story-nft (recipient principal) (token-uri-input (string-ascii 256)))
    (let
        (
            (token-id (+ (var-get last-token-id) u1))
        )
        (asserts! (is-eq tx-sender (var-get contract-owner)) err-owner-only)
        (try! (nft-mint? story-nft token-id recipient))
        (var-set last-token-id token-id)
        (map-set token-uri token-id token-uri-input)
        (map-set token-owners token-id recipient)
        (map-set token-story-progress token-id {
            current-chapter: u1,
            story-path: (list u1),
            completed: false
        })
        (ok token-id)))

(define-public (create-chapter 
    (chapter-id uint)
    (title (string-ascii 100))
    (content (string-ascii 500))
    (choice-a (string-ascii 200))
    (choice-b (string-ascii 200))
    (next-chapter-a (optional uint))
    (next-chapter-b (optional uint))
    (is-final bool))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) err-owner-only)
        (map-set story-chapters chapter-id {
            title: title,
            content: content,
            choice-a: choice-a,
            choice-b: choice-b,
            choice-a-votes: u0,
            choice-b-votes: u0,
            next-chapter-a: next-chapter-a,
            next-chapter-b: next-chapter-b,
            is-final: is-final
        })
        (ok true)))

(define-public (vote-on-chapter (token-id uint) (chapter-id uint) (choice bool))
    (let
        (
            (token-owner (unwrap! (map-get? token-owners token-id) err-token-not-found))
            (progress (unwrap! (map-get? token-story-progress token-id) err-token-not-found))
            (chapter (unwrap! (map-get? story-chapters chapter-id) err-chapter-not-found))
            (voter-key {chapter-id: chapter-id, voter: tx-sender})
        )
        (asserts! (is-eq tx-sender token-owner) err-not-token-owner)
        (asserts! (is-eq (get current-chapter progress) chapter-id) err-invalid-choice)
        (asserts! (not (get completed progress)) err-story-completed)
        (asserts! (is-none (map-get? chapter-voters voter-key)) err-already-voted)
        
        (map-set chapter-voters voter-key true)
        
        (if choice
            (map-set story-chapters chapter-id (merge chapter {
                choice-a-votes: (+ (get choice-a-votes chapter) u1)
            }))
            (map-set story-chapters chapter-id (merge chapter {
                choice-b-votes: (+ (get choice-b-votes chapter) u1)
            })))
        
        (ok true)))

(define-public (advance-story (token-id uint))
    (let
        (
            (token-owner (unwrap! (map-get? token-owners token-id) err-token-not-found))
            (progress (unwrap! (map-get? token-story-progress token-id) err-token-not-found))
            (current-chapter-id (get current-chapter progress))
            (chapter (unwrap! (map-get? story-chapters current-chapter-id) err-chapter-not-found))
            (choice-a-votes (get choice-a-votes chapter))
            (choice-b-votes (get choice-b-votes chapter))
            (winning-choice (>= choice-a-votes choice-b-votes))
            (next-chapter (if winning-choice 
                            (get next-chapter-a chapter)
                            (get next-chapter-b chapter)))
        )
        (asserts! (is-eq tx-sender token-owner) err-not-token-owner)
        (asserts! (not (get completed progress)) err-story-completed)
        (asserts! (or (> choice-a-votes u0) (> choice-b-votes u0)) err-invalid-choice)
        
        (if (is-some next-chapter)
            (let
                (
                    (next-id (unwrap-panic next-chapter))
                    (new-path (unwrap! (as-max-len? (append (get story-path progress) next-id) u20) err-invalid-choice))
                )
                (map-set token-story-progress token-id {
                    current-chapter: next-id,
                    story-path: new-path,
                    completed: false
                })
                (ok next-id))
            (begin
                (map-set token-story-progress token-id (merge progress {
                    completed: true
                }))
                (ok u0)))))

(define-read-only (get-chapter (chapter-id uint))
    (map-get? story-chapters chapter-id))

(define-read-only (get-token-progress (token-id uint))
    (map-get? token-story-progress token-id))

(define-read-only (has-voted (token-id uint) (chapter-id uint) (voter principal))
    (is-some (map-get? chapter-voters {chapter-id: chapter-id, voter: voter})))

(define-read-only (get-chapter-results (chapter-id uint))
    (match (map-get? story-chapters chapter-id)
        chapter (some {
            choice-a-votes: (get choice-a-votes chapter),
            choice-b-votes: (get choice-b-votes chapter),
            winner: (if (>= (get choice-a-votes chapter) (get choice-b-votes chapter)) "A" "B")
        })
        none))

(define-public (set-contract-owner (new-owner principal))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) err-owner-only)
        (var-set contract-owner new-owner)
        (ok true)))

(begin
    (try! (create-chapter u1 
        "The Beginning" 
        "You stand at the entrance of a mysterious castle. The ancient doors creak in the wind, and you can hear strange sounds echoing from within. What do you choose to do?"
        "Enter through the main gate with caution"
        "Sneak around to find a back entrance"
        (some u2)
        (some u3)
        false))
    
    (try! (create-chapter u2
        "The Grand Hall"
        "You push open the heavy doors and enter a magnificent hall filled with portraits of long-dead nobles. Their eyes seem to follow your movement. Suddenly, you hear footsteps approaching."
        "Hide behind a large pillar"
        "Stand your ground and face whoever is coming"
        (some u4)
        (some u5)
        false))
    
    (try! (create-chapter u3
        "The Garden Path"
        "You discover a secret garden entrance overgrown with thorny vines. As you carefully make your way through, you notice glowing symbols carved into the garden walls."
        "Touch one of the glowing symbols"
        "Ignore the symbols and continue forward"
        (some u6)
        (some u7)
        false))
    
    (try! (create-chapter u4
        "Hidden in Shadows"
        "From behind the pillar, you watch as a ghostly figure glides across the hall. It doesn't notice you, but drops something shiny before disappearing. You've found a magical amulet that grants you wisdom for the final challenge ahead."
        "Take the amulet and proceed"
        "Leave the amulet and retreat"
        none
        none
        true))
    
    (try! (create-chapter u5
        "Brave Confrontation"
        "You stand tall as a friendly castle guardian approaches. Impressed by your courage, they offer you a choice of rewards before the final trial."
        "Accept the sword of valor"
        "Accept the shield of protection"
        none
        none
        true))
    
    (try! (create-chapter u6
        "Mystical Discovery"
        "The symbol glows brighter at your touch, revealing ancient magic words that will help you in your final quest. You've gained powerful knowledge."
        "Memorize the magic words"
        "Write them down carefully"
        none
        none
        true))
    
    (try! (create-chapter u7
        "The Final Path"
        "You reach the castle's secret chamber where a great treasure awaits, but your journey was longer due to avoiding the magical shortcuts. Still, you've completed your adventure through determination alone."
        "Claim your hard-earned treasure"
        "Share the treasure with others"
        none
        none
        true))
)
