require "net/http"
require "timeout"

module LlmAdapters
  # Groq's OpenAI-compatible chat completions API, asked for JSON that must
  # match a schema ("structured outputs", strict mode).
  # Docs: https://console.groq.com/docs/structured-outputs
  class Groq
    ENDPOINT = URI("https://api.groq.com/openai/v1/chat/completions")
    DEFAULT_MODEL = "openai/gpt-oss-20b".freeze # small and fast; supports strict JSON schemas
    TIMEOUT_SECONDS = 4

    attr_reader :model

    def initialize(api_key:, model: DEFAULT_MODEL)
      @api_key = api_key
      @model = model
    end

    def name = "Groq"

    def complete_json(system:, user:, schema:)
      body = {
        model: model, temperature: 0, max_completion_tokens: 1024,
        messages: [ { role: "system", content: system }, { role: "user", content: user } ],
        response_format: { type: "json_schema", json_schema: { name: "intent", strict: true, schema: schema } }
      }
      response = Timeout.timeout(TIMEOUT_SECONDS) { post(body) }
      raise Error, "Groq answered HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

      answer = JSON.parse(JSON.parse(response.body).dig("choices", 0, "message", "content").to_s)
      raise Error, "Groq's answer was not a JSON object" unless answer.is_a?(Hash)
      answer
    rescue Timeout::Error, JSON::ParserError, SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError => e
      raise Error, "Groq call failed: #{e.class}"
    end

    private

    def post(body)
      http = Net::HTTP.new(ENDPOINT.host, ENDPOINT.port)
      http.use_ssl = true
      http.open_timeout = TIMEOUT_SECONDS
      http.read_timeout = TIMEOUT_SECONDS
      http.write_timeout = TIMEOUT_SECONDS
      http.post(ENDPOINT.path, body.to_json, "Authorization" => "Bearer #{@api_key}", "Content-Type" => "application/json")
    end
  end
end
