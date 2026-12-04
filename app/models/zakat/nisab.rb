# The nisab threshold in a given currency on a given date, priced from
# Sure's own XAU/XAG exchange rates (quoted per troy ounce).
class Zakat::Nisab
  BASES = %w[gold_85g silver_595g lower_of_two].freeze

  attr_reader :basis, :currency, :date

  def initialize(basis:, currency:, date:)
    @basis = basis.to_s
    @currency = currency
    @date = date
  end

  def gold_per_gram
    return @gold_per_gram if defined?(@gold_per_gram)

    @gold_per_gram = price_per_gram("XAU")
  end

  def silver_per_gram
    return @silver_per_gram if defined?(@silver_per_gram)

    @silver_per_gram = price_per_gram("XAG")
  end

  def threshold
    return @threshold if defined?(@threshold)

    @threshold = case basis
    when "gold_85g" then gold_threshold
    when "silver_595g" then silver_threshold
    when "lower_of_two"
      gold = gold_threshold
      silver = silver_threshold
      [ gold, silver ].min if gold && silver
    end
  end

  def source
    threshold ? :rates : :missing
  end

  def detail
    {
      basis: basis,
      gold_per_gram: (gold_per_gram if uses?(:gold)),
      silver_per_gram: (silver_per_gram if uses?(:silver)),
      source: source
    }
  end

  private
    def uses?(metal)
      basis == "lower_of_two" || basis == (metal == :gold ? "gold_85g" : "silver_595g")
    end

    def gold_threshold
      gold_per_gram && gold_per_gram * Zakat::Config.nisab_grams(:gold)
    end

    def silver_threshold
      silver_per_gram && silver_per_gram * Zakat::Config.nisab_grams(:silver)
    end

    # A missing rate is nil, never zero: a zero nisab would make everyone liable.
    def price_per_gram(metal)
      Money.new(1, metal).exchange_to(currency, date: date) / Zakat::Config.troy_ounce_grams
    rescue Money::ConversionError
      nil
    end
end
