// SPDX-License-Identifier: Apache-2.0
// Backend-neutral decoder schedule. Dispatches borrow resident weight buffers.
package std.llm_gpu_plan

const CHECKPOINTS = 4

struct WeightPart
  buffer
  rows
end struct

struct GraphDispatch
  operation
  backing
  parameters
  groupsX
  groupsY
  perToken
  waitBefore
end struct

struct GraphPlan
  arenaWords
  states
  initialization
  body
  head
  heads
  batch
  input
  hidden
  logits
  vocabularySize
  best
end struct

struct GraphState
  words
  recurrent
end struct
