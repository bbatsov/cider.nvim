(ns bakery.orders-test
  (:require [bakery.orders :as orders]
            [clojure.test :refer [deftest is testing]]))

(deftest total
  (testing "an empty order costs nothing"
    (is (= 0 (orders/total {}))))
  (testing "each item counts as many times as it was ordered"
    (is (= 8.2 (orders/total {:croissant 2 :eclair 1})))))

(deftest receipt
  (is (= ["2 x croissant"] (orders/receipt {:croissant 2}))))
