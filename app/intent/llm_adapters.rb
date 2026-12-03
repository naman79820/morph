# Language-model providers behind one small interface, so the intent engine
# does not care which provider is in use. An adapter has:
#
#   name                              "Groq", for the on-screen tier label
#   complete_json(system:, user:, schema:)   -> Hash, or raises LlmAdapters::Error
#
# The API key comes from the environment and is never committed. With no
# key there is no adapter, and the engine runs on rules alone.
module LlmAdapters
  # Anything that stops the model from answering: no network, a timeout,
  # a refusal from the provider, or an answer that is not JSON.
  Error = Class.new(StandardError)

  def self.default
    key = ENV["GROQ_API_KEY"].presence
    key && Groq.new(api_key: key, model: ENV["GROQ_MODEL"].presence || Groq::DEFAULT_MODEL)
  end
end
