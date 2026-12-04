module Zakat
  # One question the user can answer about an account or one of its holdings.
  # options: [{ value: "yes", label_key: "zakat.answers.questions.hold_to_sell.options.yes" }, ...]
  # answer: the stored value, or nil. note: free text kept with the answer
  # (the description for an Other Asset of kind "other").
  Question = Data.define(:key, :account, :security, :options, :answer, :note) do
    def initialize(note: nil, **attrs)
      super
    end

    def answered? = !answer.nil?
  end
end
