// SPDX-License-Identifier: Apache-2.0
// Backend-neutral decoder schedule. Dispatches borrow resident weight buffers.
package std.llm_gpu_plan

const CHECKPOINTS = 4
const CANDIDATE_LIMIT = 64
const CANDIDATE_CAPACITY = 2048
const CANDIDATE_TILE_LIMIT = 256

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
  sampling
  candidateOutput
end struct

struct CandidateLogits
  // Count and cutoff token ID, followed by (token ID, float32 score) pairs.
  data
end struct

struct GraphState
  words
  recurrent
end struct
