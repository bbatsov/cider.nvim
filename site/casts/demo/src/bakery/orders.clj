(ns bakery.orders
  (:require [clojure.string :as str]))

(def prices
  {:croissant 2.5
   :baguette  1.8
   :eclair    3.2})

(defn total
  "The price of an order, a map of items to how many of each."
  [order]
  (reduce-kv (fn [sum item n] (+ sum (* n (prices item)))) 0 order))

(defn receipt
  "A line for each item of an order."
  [order]
  (for [[item n] order]
    (str n " x " (name item))))

(comment
  (total {:croissant 2 :eclair 1})
  (run! println (receipt {:croissant 2 :baguette 1}))
  )
