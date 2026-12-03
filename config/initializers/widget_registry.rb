# Validate every widget declaration at boot (and after each code reload in
# development), so a bad declaration fails loudly instead of at request time.
Rails.application.config.to_prepare do
  Widgets.registry.validate!(view_dir: Rails.root.join("app/views/widgets"))
end
