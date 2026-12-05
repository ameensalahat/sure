class OtherAsset < ApplicationRecord
  include Accountable

  # The kinds of asset zakat can tell apart. The form shows them only to users
  # with zakat enabled. No inclusion validation: existing assets (e.g. from
  # imports) may hold other values and must keep saving.
  SUBTYPES = {
    "receivable" => { short: "Money Owed", long: "Money owed to me" },
    "cheque" => { short: "Cheque", long: "Cheque received" },
    "deposit" => { short: "Deposit", long: "Refundable deposit" },
    "trade_goods" => { short: "Trade Goods", long: "Goods held for resale" },
    "gold_silver" => { short: "Gold or Silver", long: "Physical gold or silver" },
    "belongings" => { short: "Belongings", long: "Personal belongings or collectibles" },
    "work_equipment" => { short: "Work Equipment", long: "Equipment used for work" },
    "store_credit" => { short: "Store Credit", long: "Gift card or store credit" },
    "other" => { short: "Other", long: "Other / not sure" }
  }.freeze

  class << self
    def color
      "#12B76A"
    end

    def icon
      "plus"
    end

    def classification
      "asset"
    end
  end
end
