// Model-specific reasoning prompt and decode-rate smoke test.
import std.llm as llm
import std.llm_chat as chat
import std.llm_settings as cfg
import std.string as strings

function main(args)
  if len(args) != 1 then return 2 end if
  settings = cfg.Settings.defaults(args[0])
  settings.systemPrompt = "Answer in German."
  settings.reasoningMode = "on"
  encoded = try(settings.toJson())
  if typeof(encoded) == "error" then return encoded end if
  loaded = try(cfg.Settings.fromJson(encoded))
  if typeof(loaded) == "error" or loaded.systemPrompt != settings.systemPrompt or loaded.reasoningMode != "on" then return error(1785, "reasoning JSON roundtrip failed") end if
  xml = try(cfg.Settings.fromXml("<llm><modelPath>model.gguf</modelPath><systemPrompt>Deutsch</systemPrompt><reasoningMode>off</reasoningMode></llm>"))
  if typeof(xml) == "error" or xml.reasoningMode != "off" then return error(1785, "reasoning XML failed") end if
  stats = llm.GenerationStats(500, 101, 0, 5000, 1000, "eog")
  if chat.formatTokenRate(chat.tokensPerSecond(stats)) != "25.0" then return error(1785, "decode rate failed") end if
  conversation = try(chat.Chat.open(settings))
  if typeof(conversation) == "error" then return conversation end if
  if not strings.contains(conversation.formatPrompt(), "Answer in German.") then conversation.close() return error(1785, "system prompt missing") end if
  if conversation.profile != "qwen35" or not strings.endsWith(conversation.formatPrompt(), "<think>\n") then conversation.close() return error(1785, "thinking prompt missing") end if
  settings.reasoningMode = "off"
  if not strings.endsWith(conversation.formatPrompt(), "<think>\n\n</think>\n\n") then conversation.close() return error(1785, "non-thinking prompt missing") end if
  conversation.close()
  print "reasoning ok"
  return 0
end function
