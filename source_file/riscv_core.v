//////////////////////////////////////////////////////////////////////////////////
// Project Name : CK_riscv
// Engineer    : xjs (modified)
// Date        : 2026.04.23
// Version     : 3.6-clean-opt-bht-btb-on
// Description : RV32/RV64 五级流水线 RISC-V Core（ICache/DCache，可选分支预测）
//               特点：1. IF/ID/EX/MEM/WB 五级流水线
//                     2. ICache/DCache + SRAM bridge
//                     3. Load/store one-shot 保护与 EX/MEM 实例序号匹配
//                     4. EX/MEM live read 修复 stall 场景下的旧操作数问题
//                     5. BHT/BTB 分支预测已打开并参与 PC 选择
//               清理：1. 关闭调试打印，保留干净仿真输出
//                     2. 统一命名与注释，修正 ALU_src 命名
//                     3. 已例化 BHT/BTB，保留 BTB 目标安全过滤与误预测恢复
//////////////////////////////////////////////////////////////////////////////////
`include "defines.v"

module riscv_core (
  // --- 系统信号 ---
  input  wire sys_clk,   // 系统时钟信号
  input  wire sys_rst_n, // 系统异步复位信号 (低电平有效)

  // --- 测试信号 ---
  output wire led_test   // LED 测试信号
);

//=================================================================================
// Parameter Definition
//=================================================================================
  // 打开 BHT/BTB：预测命中且目标安全时，IF 阶段按 BTB 目标取指。
  // 注意：打开预测器后必须重新跑完整回归，确认预测恢复路径无误。
  localparam ENABLE_BRANCH_PRED = 1'b1;

//=================================================================================
// Signal Definition
//=================================================================================
  // -------------------------- IF 阶段信号 --------------------------
  wire [`PC_SIZE-1   :0]  pc;                // 当前 PC
  wire [`PC_SIZE-1   :0]  pc_plus4;          // PC + 4
  wire [`PC_SIZE-1   :0]  pc_next;           // 下一条 PC
  wire [`PC_SIZE-1   :2]  BJU_pc_target;     // BJU 跳转目标 word address，低 2 位固定补 0
  wire                    BJU_taken;         // BJU 跳转使能
  wire [`INST_WIDTH-1:0]  inst_data;         // ICache 指令数据
  wire [`PC_SIZE-1   :0]  IFID_pc;           // IF/ID 阶段 PC
  wire [`INST_WIDTH-1:0]  IFID_inst;         // IF/ID 阶段指令
  wire                    IFID_Flush;        // IF/ID 冲刷信号
  wire [1            :0]  PC_sel;            // PC 下一地址选择

  // -------------------------- BHT/BTB 信号 --------------------------
  wire                    Predict;           // BHT 预测结果
  wire [`PC_SIZE-1:0]     BTB_PC;            // BTB 预测 PC
  wire [`PC_SIZE-1:0]     EX_PC_Plus_4;      // EX 阶段 PC + 4
  wire                    is_branch;         // 是否为分支指令
  wire                    Predict_Taken;     // 预测跳转使能
  wire [`XLEN-1:0]        EX_ALU_Result;     // EX 阶段真实下一 PC，供 PC/BTB 使用
  wire                    BTB_Valid;         // BTB 有效信号
  wire                    mispredict;        // 预测错误信号

  // -------------------------- ID 阶段信号 --------------------------
  wire [`XLEN-1:0]        Regfile_rs1_data;     // Regfile ID rs1 数据
  wire [`XLEN-1:0]        Regfile_rs2_data;     // Regfile ID rs2 数据
  wire [`XLEN-1:0]        Regfile_ex_rs1_data;   // Regfile EX 实时 rs1 数据，用于刷新 held IDEX operand
  wire [`XLEN-1:0]        Regfile_ex_rs2_data;   // Regfile EX 实时 rs2 数据，用于刷新 held IDEX operand
  wire [`XLEN-1:0]        Regfile_mem_rs2_data;  // Regfile MEM 实时 rs2 数据，用于 store data
  wire [`XLEN-1:0]        ImmGen_imm;            // ImmGen 立即数
  wire                    CtrlGen_wb_en;     // CtrlGen 写回使能
  wire                    CtrlGen_wb_L;      // CtrlGen 写回源选择
  wire                    CtrlGen_mem_ren;   // CtrlGen 内存读使能
  wire                    CtrlGen_mem_wen;   // CtrlGen 内存写使能
  wire [2:0]              CtrlGen_mem_type;  // CtrlGen 内存访问类型
  wire [1:0]              CtrlGen_alu_src1_sel; // CtrlGen ALU 操作数1选择
  wire [1:0]              CtrlGen_alu_src2_sel; // CtrlGen ALU 操作数2选择
  wire [4:0]              CtrlGen_alu_ctl;   // CtrlGen ALU 操作控制
  wire                    CtrlGen_csr_en;    // CtrlGen CSR 访问使能
  wire                    ID_Predict_Taken;  // ID 阶段预测跳转使能

  // -------------------------- ID/EX 流水线信号 --------------------------
  wire [`XLEN-1:0]        IDEX_rs1_data;     // ID/EX rs1 数据
  wire [`XLEN-1:0]        IDEX_rs2_data;     // ID/EX rs2 数据
  wire [`XLEN-1:0]        IDEX_imm;          // ID/EX 立即数
  wire [`INST_WIDTH-1:0]  IDEX_inst;         // ID/EX 指令
  wire [`PC_SIZE-1:0]    IDEX_pc;           // ID/EX PC
  wire                    IDEX_wb_en;        // ID/EX 写回使能
  wire                    IDEX_wb_L;         // ID/EX 写回源选择
  wire                    IDEX_mem_ren;      // ID/EX 内存读使能
  wire                    IDEX_mem_wen;      // ID/EX 内存写使能
  wire [2:0]              IDEX_mem_type;     // ID/EX 内存访问类型
  wire [1:0]              IDEX_alu_src1_sel; // ID/EX ALU 操作数1选择
  wire [1:0]              IDEX_alu_src2_sel; // ID/EX ALU 操作数2选择
  wire [4:0]              IDEX_alu_ctl;      // ID/EX ALU 操作控制
  wire                    IDEX_csr_en;       // ID/EX CSR 访问使能
  wire                    IDEX_flush;        // ID/EX 冲刷信号
  wire                    EX_Predict_Taken;  // EX 阶段预测跳转使能

  // -------------------------- EX 阶段信号 --------------------------
  wire [1:0]              forwardA;          // Forward rs1 选择
  wire [1:0]              forwardB;          // Forward rs2 选择
  wire [`XLEN-1:0]        forwardA_rs1;      // Forward 后 rs1 数据
  wire [`XLEN-1:0]        forwardB_rs2;      // Forward 后 rs2 数据
  wire                    dcache_load_forwardA; // DCache load valid 同拍前递到 EX.rs1
  wire                    dcache_load_forwardB; // DCache load valid 同拍前递到 EX.rs2
  wire [`XLEN-1:0]        forwardA_rs1_ex;   // EX 阶段最终 rs1，含 DCache load 前递
  wire [`XLEN-1:0]        forwardB_rs2_ex;   // EX 阶段最终 rs2，含 DCache load 前递
  wire [`XLEN-1:0]        ALU_src1;          // ALU 操作数1
  wire [`XLEN-1:0]        ALU_src2;          // ALU 操作数2
  wire [`XLEN-1:0]        ALU_result;        // ALU 结果
  wire                    alu_busy;          // ALU 多周期忙碌信号
  wire [`XLEN-1:0]        CSR_W_Data;        // CSR 写数据
  wire [`XLEN-1:0]        inst27;            // CSR 写数据选择（inst[19:15]零扩展）
  wire [`XLEN-1:0]        CSR_R_Data;        // CSR 读数据
  wire [`XLEN-1:0]        CSR_MEPC;          // CSR mepc，供 mret 重定向 PC 使用
  wire [`XLEN-1:0]        CSR_MTVEC_unused;  // 当前暂未实现异常入口跳转，连接 mtvec 用于避免输出悬空
  wire                    lint_unused_sink;  // 读取当前保留但未参与主功能的信号，避免 lint 未读告警
  wire [`XLEN-1:0]        ALU_result1;       // ALU/CSR 结果选择
  wire                    is_mret_ex;        // EX 阶段 mret 指令
  wire                    redirect_taken;    // EX 阶段真实重定向：branch/jump/mret
  wire [`PC_SIZE-1:2]     redirect_pc_target_word; // EX 阶段真实重定向目标字地址，低 2 位固定为 0

  // -------------------------- EX/MEM 流水线信号 --------------------------
  wire                    EXMEM_wb_en;       // EX/MEM 写回使能
  wire                    EXMEM_wb_L;        // EX/MEM 写回源选择
  wire                    EXMEM_mem_ren;     // EX/MEM 内存读使能
  wire                    EXMEM_mem_wen;     // EX/MEM 内存写使能
  wire [2:0]              EXMEM_mem_type;    // EX/MEM 内存访问类型
  wire [4:0]              EXMEM_rd_addr;     // EX/MEM 目的寄存器地址
  wire [4:0]              EXMEM_rs2_addr;    // EX/MEM 源寄存器 2 地址
  wire [`XLEN-1:0]        EXMEM_alu_result;  // EX/MEM ALU 结果
  wire [`XLEN-1:0]        EXMEM_rs2_data;    // EX/MEM rs2 数据

  // -------------------------- MEM 阶段信号 --------------------------
  wire                    forwardC;          // Forward 写数据选择
  wire [`XLEN-1:0]        mem_write_data;    // Forward 后写数据
  wire [`XLEN-1:0]        dcache_wr_data_aligned; // STU 对齐写数据
  wire [`XLEN_MW-1:0]     dcache_wr_strb;    // STU 写掩码
  wire                    dcache_req_valid;  // DCache 数据有效
  wire                    dcache_busy;       // DCache busy 输出，当前仅用于 lint 保留
  wire [`XLEN-1:0]        dcache_rdata_out;  // DCache 块数据
  wire [`XLEN-1:0]        formatted_load_data; // LDU 格式化后数据
  wire [`XLEN-1:0]        Dram_rdata;        // 最终 MEM 读数据
  wire                    safe_mem_ren;      // DCache one-shot 保护后的读请求
  wire                    safe_mem_wen;      // DCache one-shot 保护后的写请求

  // -------------------------- MEM/WB 流水线信号 --------------------------
  wire                    MEMWB_wb_en;       // MEM/WB 写回使能
  wire                    MEMWB_wb_L;        // MEM/WB 写回源选择
  wire [`XLEN-1:0]        MEMWB_DCache_data; // MEM/WB DCache 数据
  wire [`XLEN-1:0]        MEMWB_alu_result;  // MEM/WB ALU 结果
  wire [4:0]              MEMWB_rd_addr;     // MEM/WB 目的寄存器地址

  // -------------------------- WB 阶段信号 --------------------------
  wire [`XLEN-1:0]        WB_rd_data;        // WB 最终写回数据
  wire                    regfile_wb_en;     // Regfile 实际写使能，MEM/WB stall 时禁止重复写

  // -------------------------- ICache 子系统信号 --------------------------
  wire                    icache_busy;      // ICache 停顿信号
  wire                    cache_m_req;       // ICache 内存读请求
  wire [16:2]             cache_m_addr;      // ICache 内存读 word address
  wire                    cache_m_ready;     // ICache 内存读就绪
  wire                    cache_m_vld;       // ICache 内存读有效
  wire [`CACHE_LINE_W-1:0] cache_m_data;     // ICache 内存读数据
  wire                    sram_rd;           // ICache SRAM 读使能
  wire [16:2]             sram_addr;         // ICache SRAM word address
  wire [`INST_WIDTH-1:0]  sram_rdata;        // ICache SRAM 读数据
  wire [`PADDR_WIDTH-1:2]   icache_fetch_addr;  // ICache lookup word address
  wire [`PADDR_WIDTH-1:2]   icache_inst_addr;   // Word address paired with inst_data
  wire                    icache_cpu_req;     // ICache request gated by IF/ID accept ability

  // -------------------------- DCache 子系统信号 --------------------------
  // DCache AXI 信号
  wire                    d_ar_valid, d_ar_ready;
  wire [`PADDR_WIDTH-1:0] d_ar_addr;
  wire                    d_r_valid,  d_r_ready;
  wire [`XLEN-1:0]        d_r_data;
  wire                    d_aw_valid, d_aw_ready;
  wire [`PADDR_WIDTH-1:0] d_aw_addr;
  wire                    d_w_valid,  d_w_ready;
  wire [`XLEN-1:0]        d_w_data;
  wire [`XLEN_MW-1:0]     d_w_strb;
  wire                    d_b_valid,  d_b_ready;
  // DCache SRAM 信号
  wire                    d_sram_rd_en;
  wire                    d_sram_wr_en;
  wire [2:0]              d_sram_mem_op;
  wire [`XLEN-1:0]        d_sram_wdata;
  wire [`XLEN-1:0]        d_sram_rdata;
  wire [`PADDR_WIDTH-1:0]             d_sram_addr;       // 截取后的 16 位地址

  // -------------------------- 全局 Stall/Flush 控制信号 --------------------------
  wire                    HD_pc_stall;       // HazardDetect PC 停顿
  wire                    HD_ifid_stall;     // HazardDetect IF/ID 停顿
  wire                    HD_idex_flush;     // HazardDetect ID/EX 冲刷
  wire                    stall_all;         // 全流水线停顿（Cache Miss）
  wire                    stall_frontend;    // 前端停顿（ALU 忙碌）
  wire                    final_pc_stall;    // 最终 PC 停顿
  wire                    final_ifid_stall;  // 最终 IF/ID 停顿
  wire                    final_idex_stall;  // 最终 ID/EX 停顿
  wire                    final_exmem_stall; // 最终 EX/MEM 停顿
  wire                    final_memwb_stall; // 最终 MEM/WB 停顿
  wire                    insert_exmem_bubble; // 插入 EX/MEM 气泡
  wire                    exmem_stall;      // EX/MEM 保持信号，供 DCache 协同

//=================================================================================
// Logical
//=================================================================================
  // -------------------------- 1. 全局 Stall/Flush 控制中枢 --------------------------
  // 设计原则：
  // 1) ICache miss 会冻结整条流水线，避免 IFID 保持同一条指令时 ID/EX 重复发射；
  // 2) DCache 不能只看 busy，因为 DCache 在 IDLE->CMP 第一拍 busy 仍为 0；
  //    load 必须等 o_DCache_cpu_valid，store 必须等 B 通道响应；
  // 3) MEM/WB 不能被 ICache miss 无条件冻结，否则 load 数据 valid 的那一拍会被错过；
  // 4) structural stall 时禁止 flush 覆盖 stall，避免把正在 EX/MEM 或 ID/EX 中等待的指令清掉。

  wire dcache_load_valid;
  wire dcache_store_done;
  wire dcache_load_wait;
  wire dcache_store_wait;
  wire dcache_mem_wait;
  wire structural_hold;

  // EX/MEM 访存实例序号：跟随 EX/MEM 流水线一起前进。
  // 用于区分“同地址、同类型、同 rd”的不同 load/store 实例。
  // CoreMark post-sort 会反复执行同一个地址的 lh x10,0(a5)，
  // 如果只用 addr/type/rd 匹配 done_hold，后一条 load 会被误判成已完成。
  reg  [7:0] exmem_mem_seq;
  wire redirect_fire;
  wire redirect_pending_fire; // stall 解除后触发之前挂起的重定向
  wire [1:0] redirect_sel_now; // 当前 EX 指令对应的 PC 修正选择
  wire [`PC_SIZE-1:0] pc_redirect_target; // 送入 PC 的真实重定向目标
  reg redirect_pending; // structural_hold 期间暂存的重定向请求
  reg [1:0] redirect_sel_pending; // 挂起重定向对应的 PC_sel
  reg [`PC_SIZE-1:0] redirect_target_pending; // 挂起重定向对应的目标 PC

  // 当 ICache/DCache stall 把 EX/MEM 保持住时，同一条访存只能向 DCache 发射一次。
  //
  // 关键修复：
  // 之前 safe_mem_wen 只在 store response done 后才被抑制。CoreMark v6 日志显示，
  // 同一条 store 在等待 B 响应期间 safe_mem_wen 会连续拉高 4~5 拍：
  //   addr/data/strb 完全相同的 ALL_STORE 连续出现。
  //
  // 正确做法是：请求被 DCache 真正接收/发出后，记录 request-sent 身份，并在 EX/MEM 保持期间
  // 禁止再次发射同一条访存；同时继续等待真正的 load_valid / store_done。
  reg                     dcache_load_req_sent_hold;
  reg                     dcache_store_req_sent_hold;
  reg                     dcache_load_done_hold;
  reg                     dcache_store_done_hold;

  reg [`XLEN-1:0]         dcache_load_req_addr_hold;
  reg [2:0]               dcache_load_req_type_hold;
  reg [7:0]               dcache_load_req_seq_hold;
  reg [`XLEN-1:0]         dcache_store_req_addr_hold;
  reg [2:0]               dcache_store_req_type_hold;
  reg [`XLEN-1:0]         dcache_store_req_data_hold;
  reg [7:0]               dcache_store_req_seq_hold;

  reg [`XLEN-1:0]         dcache_load_done_addr_hold;
  reg [2:0]               dcache_load_done_type_hold;
  reg [7:0]               dcache_load_done_seq_hold;
  reg [`XLEN-1:0]         dcache_store_done_addr_hold;
  reg [2:0]               dcache_store_done_type_hold;
  reg [`XLEN-1:0]         dcache_store_done_data_hold;
  reg [7:0]               dcache_store_done_seq_hold;

  wire                    dcache_load_req_sent_match;
  wire                    dcache_store_req_sent_match;
  wire                    dcache_load_done_match;
  wire                    dcache_store_done_match;

  assign dcache_load_req_sent_match =
         dcache_load_req_sent_hold &&
         EXMEM_mem_ren &&
         (exmem_mem_seq    == dcache_load_req_seq_hold) &&
         (EXMEM_alu_result == dcache_load_req_addr_hold) &&
         (EXMEM_mem_type   == dcache_load_req_type_hold);

  assign dcache_store_req_sent_match =
         dcache_store_req_sent_hold &&
         EXMEM_mem_wen &&
         (exmem_mem_seq    == dcache_store_req_seq_hold) &&
         (EXMEM_alu_result == dcache_store_req_addr_hold) &&
         (EXMEM_mem_type   == dcache_store_req_type_hold) &&
         (mem_write_data   == dcache_store_req_data_hold);

  assign dcache_load_done_match =
         dcache_load_done_hold &&
         EXMEM_mem_ren &&
         (exmem_mem_seq    == dcache_load_done_seq_hold) &&
         (EXMEM_alu_result == dcache_load_done_addr_hold) &&
         (EXMEM_mem_type   == dcache_load_done_type_hold);

  assign dcache_store_done_match =
         dcache_store_done_hold &&
         EXMEM_mem_wen &&
         (exmem_mem_seq    == dcache_store_done_seq_hold) &&
         (EXMEM_alu_result == dcache_store_done_addr_hold) &&
         (EXMEM_mem_type   == dcache_store_done_type_hold) &&
         (mem_write_data   == dcache_store_done_data_hold);

  assign dcache_load_valid = EXMEM_mem_ren && dcache_req_valid;
  assign dcache_store_done = EXMEM_mem_wen && d_b_valid && d_b_ready;

  // 发射之后不再重复发射，但在数据/响应回来之前仍然保持流水线。
  assign dcache_load_wait  = EXMEM_mem_ren && !dcache_load_done_match  && !dcache_req_valid;
  assign dcache_store_wait = EXMEM_mem_wen && !dcache_store_done_match && !dcache_store_done;
  assign dcache_mem_wait   = dcache_load_wait | dcache_store_wait;

  assign stall_all       = icache_busy | dcache_mem_wait;
  assign stall_frontend  = alu_busy;
  assign structural_hold = stall_all | stall_frontend;

  assign final_pc_stall    = HD_pc_stall   | structural_hold;
  assign final_ifid_stall  = HD_ifid_stall | structural_hold;
  assign final_idex_stall  = structural_hold;
  assign final_exmem_stall = icache_busy | dcache_mem_wait;

  assign final_memwb_stall = dcache_mem_wait |
                             dcache_load_done_match |
                             dcache_store_done_match |
                             (icache_busy && !dcache_load_valid);

  assign insert_exmem_bubble = stall_frontend && !icache_busy && !dcache_mem_wait;
  assign exmem_stall = final_exmem_stall;

  always @(posedge sys_clk or negedge sys_rst_n) begin
    if (!sys_rst_n) begin
      exmem_mem_seq              <= 8'd0;
      dcache_load_req_sent_hold   <= 1'b0;
      dcache_store_req_sent_hold  <= 1'b0;
      dcache_load_done_hold       <= 1'b0;
      dcache_store_done_hold      <= 1'b0;

      dcache_load_req_addr_hold   <= {`XLEN{1'b0}};
      dcache_load_req_type_hold   <= 3'b000;
      dcache_load_req_seq_hold    <= 8'd0;
      dcache_store_req_addr_hold  <= {`XLEN{1'b0}};
      dcache_store_req_type_hold  <= 3'b000;
      dcache_store_req_data_hold  <= {`XLEN{1'b0}};
      dcache_store_req_seq_hold   <= 8'd0;

      dcache_load_done_addr_hold  <= {`XLEN{1'b0}};
      dcache_load_done_type_hold  <= 3'b000;
      dcache_load_done_seq_hold   <= 8'd0;
      dcache_store_done_addr_hold <= {`XLEN{1'b0}};
      dcache_store_done_type_hold <= 3'b000;
      dcache_store_done_data_hold <= {`XLEN{1'b0}};
      dcache_store_done_seq_hold  <= 8'd0;
    end else begin
      if (!final_exmem_stall && !insert_exmem_bubble && (IDEX_mem_ren || IDEX_mem_wen)) begin
        // EX/MEM 将接收一条新的访存指令，分配新的访存实例序号。
        exmem_mem_seq <= exmem_mem_seq + 8'd1;
      end

      if (!final_exmem_stall) begin
        // EX/MEM 可以前进，当前访存身份全部失效。
        dcache_load_req_sent_hold  <= 1'b0;
        dcache_store_req_sent_hold <= 1'b0;
        dcache_load_done_hold      <= 1'b0;
        dcache_store_done_hold     <= 1'b0;
      end else begin
        // 记录 load miss 请求已经进入 DCache/bridge 读通路。
        // 对 cache hit，dcache_load_valid 会直接置 done_hold，不需要 req_sent_hold。
        // 对 miss，看到 d_ar_valid 后再抑制重复发射，兼容 IDLE->CMP 两拍式 DCache。
        if (safe_mem_ren) begin
          // Request-latched DCache samples safe_mem_ren in IDLE/READ.
          // Once issued to DCache, suppress this same EX/MEM load until
          // dcache_req_valid returns or EX/MEM changes to a different request.
          dcache_load_req_sent_hold <= 1'b1;
          dcache_load_req_addr_hold <= EXMEM_alu_result;
          dcache_load_req_type_hold <= EXMEM_mem_type;
          dcache_load_req_seq_hold  <= exmem_mem_seq;
        end else if (dcache_load_req_sent_hold &&
                    (!EXMEM_mem_ren || !dcache_load_req_sent_match || dcache_load_valid)) begin
          dcache_load_req_sent_hold <= 1'b0;
        end

        // Request-latched DCache samples safe_mem_wen in IDLE/READ.
        // The previous top-only fix waited for d_aw_valid/d_w_valid before
        // setting req_sent_hold. V6 logs showed that safe_mem_wen therefore
        // remained high for many cycles and the same store was repeatedly
        // presented to DCache while EX/MEM was held.
        //
        // With the request-latched DCache below, safe_mem_wen is a one-shot
        // issue pulse. The DCache stores addr/data/strb internally, so it does
        // not need safe_mem_wen to remain high in CMP/WRITE/WRITE_WAIT.
        if (safe_mem_wen) begin
          dcache_store_req_sent_hold <= 1'b1;
          dcache_store_req_addr_hold <= EXMEM_alu_result;
          dcache_store_req_type_hold <= EXMEM_mem_type;
          dcache_store_req_data_hold <= mem_write_data;
          dcache_store_req_seq_hold  <= exmem_mem_seq;
        end else if (dcache_store_req_sent_hold &&
                    (!EXMEM_mem_wen || !dcache_store_req_sent_match || dcache_store_done)) begin
          dcache_store_req_sent_hold <= 1'b0;
        end

        if (dcache_load_valid) begin
          dcache_load_done_hold      <= 1'b1;
          dcache_load_done_addr_hold <= EXMEM_alu_result;
          dcache_load_done_type_hold <= EXMEM_mem_type;
          dcache_load_done_seq_hold  <= exmem_mem_seq;
        end else if (dcache_load_done_hold &&
                    (!EXMEM_mem_ren || !dcache_load_done_match)) begin
          dcache_load_done_hold <= 1'b0;
        end

        if (dcache_store_done) begin
          dcache_store_done_hold      <= 1'b1;
          dcache_store_done_addr_hold <= EXMEM_alu_result;
          dcache_store_done_type_hold <= EXMEM_mem_type;
          dcache_store_done_data_hold <= mem_write_data;
          dcache_store_done_seq_hold  <= exmem_mem_seq;
        end else if (dcache_store_done_hold &&
                    (!EXMEM_mem_wen || !dcache_store_done_match)) begin
          dcache_store_done_hold <= 1'b0;
        end
      end
    end
  end

  // -------------------------- 2. PC 选择逻辑 --------------------------
  // ==============================================================================
  // 🚀 终极防弹分支预测核对逻辑 (The Golden Rule) V2.0
  // ==============================================================================
  // 0. BTB 预测目标安全性过滤 (防止预测出越界地址导致总线永久挂死！)
  // 有效内存范围按 0x0000_0000 ~ 0x0000_7FFF 处理。
  // 时序优化：不用 32-bit 小于比较器，改为检查高位是否全 0 + 低 2 位对齐。
  wire btb_pc_in_range = ~(|BTB_PC[`PC_SIZE-1:15]);
  wire btb_pc_aligned  = (BTB_PC[1:0] == 2'b00);
  wire btb_pc_safe     = btb_pc_in_range & btb_pc_aligned;
  // 预测器打开后，只有 BHT 预测 taken、BTB 命中且目标合法时才允许预测取 BTB_PC。
  wire safe_predict_taken = ENABLE_BRANCH_PRED & Predict & BTB_Valid & btb_pc_safe;

  // 1. 判断 EX 阶段到底是不是控制流指令 (B-type / JAL / JALR / MRET)
  assign is_mret_ex = (IDEX_inst == 32'h3020_0073);

  wire is_control_flow = (IDEX_inst[6:0] == 7'b1100011) ||
                         (IDEX_inst[6:0] == 7'b1101111) ||
                         (IDEX_inst[6:0] == 7'b1100111) ||
                         is_mret_ex;

  assign redirect_taken     = BJU_taken || is_mret_ex;
  assign redirect_pc_target_word = is_mret_ex ? CSR_MEPC[`PC_SIZE-1:2] : BJU_pc_target;

  // 2. 计算 EX 阶段指令【绝对真实且正确】的下一个 PC。
  // 时序优化：在 word address 域内完成 +1 和比较，最后再补 2'b00。
  // 这样避免在 EX→IF 重定向路径上放置完整 byte address 加法/比较链。
  wire [`PC_SIZE-1:2] seq_next_pc_word  = IDEX_pc[`PC_SIZE-1:2] + {{(`PC_SIZE-3){1'b0}}, 1'b1};
  wire [`PC_SIZE-1:2] true_next_pc_word = redirect_taken ? redirect_pc_target_word : seq_next_pc_word;
  wire [`PC_SIZE-1:0] true_next_pc      = {true_next_pc_word, 2'b00};

  // 3. 捕捉幽灵预测：它根本不是跳转指令(比如 ADD)，却被 BTB 瞎指挥跳了
  wire ghost_prediction = (!is_control_flow) && EX_Predict_Taken;

  // 4. 终极预测失败判定：
  // (它是控制流指令，且 IF/ID 中下一条 PC 的 word address 不等于真实下一 PC)
  // OR (遇到了幽灵预测)。低 2 位固定为 0，不再进入比较器。
  wire pc_word_mismatch = (IFID_pc[`PC_SIZE-1:2] != true_next_pc_word);
  assign mispredict = (is_control_flow && pc_word_mismatch) || ghost_prediction;

  // 5. 让原本的 EX_ALU_Result 直接承载这条绝对正确的 PC，供 PC 和 BTB 更新使用
  assign EX_ALU_Result = true_next_pc;

  // 6. PC 选择器与重定向挂起逻辑
  // 如果 structural_hold=1 时发现 mispredict，不能立即 flush/改 PC；
  // 因此先锁存 redirect_pending，等待流水线可动后再统一冲刷并修正 PC。
  assign redirect_sel_now      = redirect_taken ? 2'd3 : 2'd2;
  assign redirect_pending_fire = redirect_pending && !structural_hold;
  assign redirect_fire         = (mispredict || redirect_pending) && !structural_hold;
  assign pc_redirect_target    = redirect_pending_fire ? redirect_target_pending : true_next_pc;

  assign PC_sel = redirect_pending_fire             ? redirect_sel_pending :
                  (mispredict && !structural_hold) ? redirect_sel_now :
                  safe_predict_taken                ? 2'd1 :
                                                      2'd0 ;

  // ICache request address.
  // Round2 zero-hit ICache makes cpu_stall depend combinationally on cpu_addr.
  // Therefore the fetch address must not be selected by icache_busy, otherwise
  // the path can form a combinational loop:
  //   icache_fetch_addr -> ICache hit/miss -> icache_busy -> icache_fetch_addr.
  // Use the current committed PC as the ICache lookup address. Hit still has
  // zero extra busy cycle, while the PC/instruction pair remains stable.
  assign pc_next = (PC_sel == 2'd0) ? pc_plus4 :
                   (PC_sel == 2'd1) ? BTB_PC :
                   (PC_sel == 2'd2) ? EX_PC_Plus_4 :
                                      pc_redirect_target;

  // ICache must not advance to a new instruction when IF/ID is held by
  // non-ICache stalls. Otherwise the returned instruction stream can run ahead
  // of IF/ID, and an instruction such as PC=0x24 may be skipped.
  // Do not include icache_busy in this gate; the ICache must continue its own
  // miss/refill transaction while it is busy.
  assign icache_cpu_req = !(HD_ifid_stall | dcache_mem_wait | stall_frontend);

  assign icache_fetch_addr = pc[`PADDR_WIDTH-1:2];

  always @(posedge sys_clk or negedge sys_rst_n) begin
    if (!sys_rst_n) begin
      redirect_pending        <= 1'b0;
      redirect_sel_pending    <= 2'd0;
      redirect_target_pending <= {`PC_SIZE{1'b0}};
    end else begin
      if (redirect_fire) begin
        redirect_pending <= 1'b0;
      end else if (mispredict && structural_hold && !redirect_pending) begin
        redirect_pending        <= 1'b1;
        redirect_sel_pending    <= redirect_sel_now;
        redirect_target_pending <= true_next_pc;
      end
    end
  end

  assign EX_PC_Plus_4 = {seq_next_pc_word, 2'b00}; // EX 阶段 PC + 4，复用 word-domain +1 结果

  // -------------------------- 3. Predict_Taken 生成 --------------------------
  assign Predict_Taken = safe_predict_taken;

  // -------------------------- 4. IFID_Flush 生成 --------------------------
  assign IFID_Flush = redirect_fire; // 预测错误或挂起重定向释放时冲刷 IF/ID

  // -------------------------- 5. IDEX_flush 生成 --------------------------
  assign IDEX_flush = (HD_idex_flush && !structural_hold) | redirect_fire; // 结构性冻结时禁止普通 Flush 覆盖 Stall

  // -------------------------- 6. inst27 生成（CSR写数据选择） --------------------------
  assign inst27 = { {(`XLEN-5){1'b0}}, IDEX_inst[19:15] }; // inst[19:15]零扩展到XLEN位

  // -------------------------- 7. Dram_rdata 生成（LDU数据有效控制） --------------------------
  // 只有当 Cache 宣布 Valid 时，才向流水线后级送出格式化后的数据
  assign Dram_rdata = dcache_req_valid ? formatted_load_data : {`XLEN{1'b0}};

  // MEM/WB stall 期间，MEMWB 寄存器会保持同一条待写回指令。
  // 这里不能用 final_memwb_stall 屏蔽写回，否则 ICache miss / 前端冻结期间，
  // MEMWB 中已经到达的 ALU 结果可能永远写不进 Regfile，导致 R_test 在跨 ICache line 后超时。
  // 重复写同一个寄存器同一个值对功能无害，因此保持原始功能优先。
  assign regfile_wb_en = MEMWB_wb_en;

  // -------------------------- 8. lint 保留信号读取 --------------------------
  // mtvec、DCache busy 以及跳转目标低位当前不参与处理器主功能，但需要显式读取，避免 SpyGlass 报未连接/未读。
  assign lint_unused_sink = (|CSR_MTVEC_unused) |
                            dcache_busy |
                            (|CSR_MEPC[1:0]);
  assign led_test = lint_unused_sink;

  // -------------------------- 9. d_sram_addr 生成（SRAM地址截取） --------------------------
  // assign d_sram_addr = d_sram_addr_full; // 截取完整地址的低16位

  //=================================================================================
  // Module Instantiation
  //=================================================================================
  // -------------------------- IF 阶段模块 --------------------------
  // PC + 4 加法器
  ALU_ADD u_ALU_ADD4_IF (
    .data0      ( `XLEN'd4 ),
    .data1      ( pc       ),
    .add_result ( pc_plus4 )
  );

  // PC 生成模块
  PC u_PC (
    .i_PC_clk          ( sys_clk       ),
    .i_PC_rst_n        ( sys_rst_n     ),
    .i_PC_hd_pc_stall  ( final_pc_stall ),
    .i_PC_cpu_stall    ( 1'b0           ),
    .i_PC_alu_busy     ( 1'b0           ),
    .i_PC_sel          ( PC_sel        ),
    .i_PC_ex_bju_pc    ( pc_redirect_target ),
    .i_PC_plus_4       ( pc_plus4      ),
    .i_PC_btb_pc       ( BTB_PC        ),
    .i_PC_ex_plus_4    ( EX_PC_Plus_4  ),
    .o_PC_if_pc        ( pc            )
  );

  // BHT/BTB 分支预测器：ENABLE_BRANCH_PRED=1 时综合并参与预测；=0 时退化为保守顺序取指。
  generate
    if (ENABLE_BRANCH_PRED) begin : gen_branch_predictor
      BHT u_BHT (
        .i_BHT_clk           ( sys_clk ),
        .i_BHT_rst_n         ( sys_rst_n ),
        .i_BHT_if_pc         ( pc[`BHT_PC_WIDTH - 1:0] ),
        .i_BHT_update_en     ( is_branch && !final_idex_stall ),
        .i_BHT_branch_taken  ( BJU_taken && !final_idex_stall ),
        .i_BHT_ex_pc         ( IDEX_pc[`BHT_PC_WIDTH - 1:0] ),
        .o_BHT_predict_taken ( Predict )
      );

      BTB u_BTB (
        .i_BTB_clk          ( sys_clk ),
        .i_BTB_rst_n        ( sys_rst_n ),
        .i_BTB_if_PC        ( pc[`PC_SIZE-1:2] ),
        .i_BTB_ex_PC        ( IDEX_pc[`PC_SIZE-1:2] ),
        .i_Branch_PC        ( EX_ALU_Result ),
        .i_BTB_branch_taken ( BJU_taken && !final_idex_stall ),
        .o_BTB_PC           ( BTB_PC ),
        .o_BTB_valid        ( BTB_Valid )
      );
    end else begin : gen_no_branch_predictor
      assign Predict   = 1'b0;
      assign BTB_PC    = {`PC_SIZE{1'b0}};
      assign BTB_Valid = 1'b0;
    end
  endgenerate

  // ==============================================================================
  // DCache 请求 one-shot 保护
  // ==============================================================================
  // DCache 请求 one-shot：同一条 EX/MEM 访存只允许发射一次。
  // 注意这里使用 req_sent_match，不是 done_match。否则在等待 DCache 响应期间，
  // safe_mem_wen/safe_mem_ren 会连续拉高，导致同一条请求被重复送入 DCache。
  assign safe_mem_ren = EXMEM_mem_ren & ~dcache_load_req_sent_match & ~dcache_load_done_match;
  assign safe_mem_wen = EXMEM_mem_wen & ~dcache_store_req_sent_match & ~dcache_store_done_match;

  // ICache 指令缓存
  ICache #(
    .ADDR_WIDTH  ( `PADDR_WIDTH ),
    .DATA_WIDTH  ( `INST_WIDTH ),
    .CACHE_DEPTH ( `ICACHE_DEPTH ),
    .LINE_WORDS  ( `ICACHE_LINE_WORDS )
  ) u_icache (
    .clk         ( sys_clk ),
    .rst_n       ( sys_rst_n ),
    .cpu_req     ( icache_cpu_req ),
    .cpu_addr    ( icache_fetch_addr ),
    .cpu_rdata   ( inst_data ),
    .cpu_stall   ( icache_busy ),
    .o_ICache_inst_addr ( icache_inst_addr ),
    .m_rd_req    ( cache_m_req ),
    .m_rd_addr   ( cache_m_addr ),
    .m_rd_ready  ( cache_m_ready ),
    .m_rd_vld    ( cache_m_vld ),
    .m_rd_data   ( cache_m_data )
  );

  // ICache SRAM 桥接器
  icache_sram_bridge u_bridge (
    .clk         ( sys_clk ),
    .rst_n       ( sys_rst_n ),
    .m_rd_req    ( cache_m_req ),
    .m_rd_addr   ( cache_m_addr ),
    .m_rd_ready  ( cache_m_ready ),
    .m_rd_vld    ( cache_m_vld ),
    .m_rd_data   ( cache_m_data ),
    .ram_rd      ( sram_rd ),
    .ram_addr    ( sram_addr ),
    .ram_rdata   ( sram_rdata )
  );

  // 指令存储器
  wrap_iram u_wrap_iram (
    .i_Iram_clk    ( sys_clk ),
    .i_Iram_mem_rd ( sram_rd ),
    .i_Iram_addr   ( sram_addr ),
    .o_Iram_rdata  ( sram_rdata )
  );

  // IF/ID 流水线寄存器
  IFID u_ifid (
    .i_IFID_clk           ( sys_clk ),
    .i_IFID_rst_n         ( sys_rst_n ),
    .i_IFID_flush         ( IFID_Flush ),
    .i_IFID_stall         ( final_ifid_stall ),
    .i_IFID_pc            ( {icache_inst_addr, 2'b00} ),
    .i_IFID_inst          ( inst_data ),
    .i_IFID_Predict_Taken ( Predict_Taken ),
    .o_IFID_pc            ( IFID_pc ),
    .o_IFID_Predict_Taken ( ID_Predict_Taken ),
    .o_IFID_inst          ( IFID_inst )
  );

  // -------------------------- ID 阶段模块 --------------------------
  // 通用寄存器文件
  Regfile u_regfile (
    .i_Regfile_clk          ( sys_clk ),
    .i_Regfile_rst_n        ( sys_rst_n ),

    // ID 阶段读端口：供 IF/ID 当前指令进入 ID/EX。
    .i_Regfile_rs1_addr     ( IFID_inst[19:15] ),
    .i_Regfile_rs2_addr     ( IFID_inst[24:20] ),
    .o_Regfile_rs1_data     ( Regfile_rs1_data ),
    .o_Regfile_rs2_data     ( Regfile_rs2_data ),

    // EX 阶段实时读端口：当 ID/EX 因 DCache stall 被保持时，
    // 原先锁存的 IDEX_rs*_data 可能已经过期；这里按 IDEX_inst 地址重新读当前 regfile。
    .i_Regfile_ex_rs1_addr  ( IDEX_inst[19:15] ),
    .i_Regfile_ex_rs2_addr  ( IDEX_inst[24:20] ),
    .o_Regfile_ex_rs1_data  ( Regfile_ex_rs1_data ),
    .o_Regfile_ex_rs2_data  ( Regfile_ex_rs2_data ),

    // MEM 阶段 store-data 实时读端口：
    // EX/MEM 被 DCache stall 保持时，EXMEM_rs2_data 可能是进入 EX/MEM 时的旧值。
    // store 真正发给 DCache/DRAM 前按 EXMEM_rs2_addr 重新读当前 Regfile。
    .i_Regfile_mem_rs2_addr ( EXMEM_rs2_addr ),
    .o_Regfile_mem_rs2_data ( Regfile_mem_rs2_data ),

    .i_Regfile_rd_en        ( regfile_wb_en ),
    .i_Regfile_rd_addr      ( MEMWB_rd_addr ),
    .i_Regfile_rd_data      ( WB_rd_data )
  );

  // 立即数生成器
  ImmGen u_imm_gen (
    .i_ImmGen_inst ( IFID_inst ),
    .o_ImmGen_imm  ( ImmGen_imm )
  );

  // 主控制单元
  CtrlGen u_main_ctrl (
    .i_CtrlGen_inst_op      ( IFID_inst[6:0] ),
    .i_CtrlGen_inst_func3   ( IFID_inst[14:12] ),
    .i_CtrlGen_inst_func7_5 ( IFID_inst[30] ),
    .i_CtrlGen_inst_func7_0 ( IFID_inst[25] ),
    .o_CtrlGen_wb_en        ( CtrlGen_wb_en ),
    .o_CtrlGen_wb_L         ( CtrlGen_wb_L ),
    .o_CtrlGen_mem_ren      ( CtrlGen_mem_ren ),
    .o_CtrlGen_mem_wen      ( CtrlGen_mem_wen ),
    .o_CtrlGen_mem_type     ( CtrlGen_mem_type ),
    .o_CtrlGen_alu_src1_sel ( CtrlGen_alu_src1_sel ),
    .o_CtrlGen_alu_src2_sel ( CtrlGen_alu_src2_sel ),
    .o_CtrlGen_alu_ctl      ( CtrlGen_alu_ctl ),
    .o_CtrlGen_csr_en       ( CtrlGen_csr_en )
  );

  // ID/EX 流水线寄存器
  IDEX u_idex (
    .i_IDEX_clk          ( sys_clk ),
    .i_IDEX_rst_n        ( sys_rst_n ),
    .i_IDEX_flush        ( IDEX_flush ),
    .i_IDEX_stall        ( final_idex_stall ),
    .i_IDEX_rs1_data     ( Regfile_rs1_data ),
    .i_IDEX_rs2_data     ( Regfile_rs2_data ),
    .i_IDEX_imm          ( ImmGen_imm ),
    .i_IDEX_inst         ( IFID_inst ),
    .i_IDEX_pc           ( IFID_pc ),
    .i_IDEX_wb_en        ( CtrlGen_wb_en ),
    .i_IDEX_wb_L         ( CtrlGen_wb_L ),
    .i_IDEX_mem_ren      ( CtrlGen_mem_ren ),
    .i_IDEX_mem_wen      ( CtrlGen_mem_wen ),
    .i_IDEX_mem_type     ( CtrlGen_mem_type ),
    .i_IDEX_alu_src1_sel ( CtrlGen_alu_src1_sel ),
    .i_IDEX_alu_src2_sel ( CtrlGen_alu_src2_sel ),
    .i_IDEX_alu_ctl      ( CtrlGen_alu_ctl ),
    .i_IDEX_csr_en       ( CtrlGen_csr_en ),
    .o_IDEX_rs1_data     ( IDEX_rs1_data ),
    .o_IDEX_rs2_data     ( IDEX_rs2_data ),
    .o_IDEX_imm          ( IDEX_imm ),
    .o_IDEX_inst         ( IDEX_inst ),
    .o_IDEX_pc           ( IDEX_pc ),
    .o_IDEX_wb_en        ( IDEX_wb_en ),
    .o_IDEX_wb_L         ( IDEX_wb_L ),
    .o_IDEX_mem_ren      ( IDEX_mem_ren ),
    .o_IDEX_mem_wen      ( IDEX_mem_wen ),
    .o_IDEX_mem_type     ( IDEX_mem_type ),
    .o_IDEX_alu_src1_sel ( IDEX_alu_src1_sel ),
    .o_IDEX_alu_src2_sel ( IDEX_alu_src2_sel ),
    .o_IDEX_alu_ctl      ( IDEX_alu_ctl ),
    .o_IDEX_csr_en       ( IDEX_csr_en ),
    .i_IDEX_predict_taken( ID_Predict_Taken ),
    .o_IDEX_predict_taken( EX_Predict_Taken )
  );

  // -------------------------- EX 阶段模块 --------------------------
  // Forward rs1 多路选择器
  mux3 u_forwardA_mux (
    .sel        ( forwardA ),
    // 使用 EX 实时读出的 Regfile 数据作为 base operand。
    // 这样 ID/EX 在 DCache stall 中长时间保持时，不会继续使用进入 ID/EX 时的旧 rs1_data。
    .data0_in   ( Regfile_ex_rs1_data ),
    .data1_in   ( EXMEM_alu_result ),
    .data2_in   ( WB_rd_data ),
    .data_out   ( forwardA_rs1 )
  );

  // ALU 操作数1 多路选择器
  mux3 u_mux_alu_src1 (
    .sel        ( IDEX_alu_src1_sel ),
    .data0_in   ( forwardA_rs1_ex ),
    .data1_in   ( IDEX_pc ),
    .data2_in   ( `XLEN'd0 ),
    .data_out   ( ALU_src1 )
  );

  // Forward rs2 多路选择器
  mux3 u_forwardB_mux (
    .sel        ( forwardB ),
    // 同理，store data / branch rs2 / ALU rs2 都使用实时读 base operand。
    .data0_in   ( Regfile_ex_rs2_data ),
    .data1_in   ( EXMEM_alu_result ),
    .data2_in   ( WB_rd_data ),
    .data_out   ( forwardB_rs2 )
  );

  // DCache load-result 同拍前递
  //
  // 场景：
  //   lw  a4,0(s0)
  //   sw  a3,0(s0)
  //   bnez a4,...
  //
  // 当 DCache load valid 返回的同一拍，ID/EX 中的消费者可能已经准备进入 EX。
  // 普通 Forward 只能从 EX/MEM_ALU 或 MEM/WB 前递；EX/MEM 是 load 时 ALU_result
  // 是地址，不能用；而 MEM/WB 可能要到本拍时钟沿后才更新。因此这里增加
  // DCache formatted_load_data -> EX operand 的旁路。
  assign dcache_load_forwardA = EXMEM_mem_ren &&
                                EXMEM_wb_L &&
                                dcache_req_valid &&
                                (EXMEM_rd_addr != 5'd0) &&
                                (EXMEM_rd_addr == IDEX_inst[19:15]);

  assign dcache_load_forwardB = EXMEM_mem_ren &&
                                EXMEM_wb_L &&
                                dcache_req_valid &&
                                (EXMEM_rd_addr != 5'd0) &&
                                (EXMEM_rd_addr == IDEX_inst[24:20]);

  assign forwardA_rs1_ex = dcache_load_forwardA ? formatted_load_data : forwardA_rs1;
  assign forwardB_rs2_ex = dcache_load_forwardB ? formatted_load_data : forwardB_rs2;

  // ALU 操作数2 多路选择器
  mux3 u_mux_alu_src2 (
    .sel        ( IDEX_alu_src2_sel ),
    .data0_in   ( forwardB_rs2_ex ),
    .data1_in   ( IDEX_imm ),
    .data2_in   ( `XLEN'd4 ),
    .data_out   ( ALU_src2 )
  );

  // ALU 算术逻辑单元
  // 说明：普通整数指令仍为组合输出；MUL/DIV/REM 由内部 MDU 多周期执行。
  //       i_ALU_out_stall 只接后级结构性停顿，保证 MDU 结果在 EX/MEM 不能接收时保持有效。
  ALU u_alu (
    .i_ALU_clk       ( sys_clk      ),
    .i_ALU_rst_n     ( sys_rst_n    ),
    .i_ALU_out_stall ( stall_all    ),
    .i_ALU_ctl       ( IDEX_alu_ctl ),
    .i_ALU_src1      ( ALU_src1     ),
    .i_ALU_src2      ( ALU_src2     ),
    .o_ALU_result    ( ALU_result   ),
    .o_ALU_busy      ( alu_busy     )
  );

  // BJU 分支判断单元
  BJU u_bju (
    .i_BJU_inst_op   ( IDEX_inst[6:0] ),
    .i_BJU_inst_func3( IDEX_inst[14:12] ),
    .i_BJU_rs1_data  ( forwardA_rs1_ex ),
    .i_BJU_rs2_data  ( forwardB_rs2_ex ),
    .i_BJU_imm       ( IDEX_imm ),
    .i_BJU_pc        ( IDEX_pc ),
    .o_BJU_taken     ( BJU_taken ),
    .o_BJU_is_branch ( is_branch ),
    .o_BJU_pc_target ( BJU_pc_target )
  );

  // CSR 写数据多路选择器
  mux2 u_mux_csr_wdata (
    .sel        ( IDEX_inst[14] ),
    .data0_in   ( forwardA_rs1_ex ),
    .data1_in   ( inst27 ),
    .data_out   ( CSR_W_Data )
  );

  // CSR 控制状态寄存器
  CSR u_CSR (
    .i_CSR_clk   ( sys_clk ),
    .i_CSR_rst_n ( sys_rst_n ),
    .i_CSR_en    ( IDEX_csr_en && !final_idex_stall ),
    .i_CSR_addr  ( IDEX_inst[31:20] ),
    .i_CSR_wdata ( CSR_W_Data ),
    .i_CSR_func3 ( IDEX_inst[14:12] ),
    .o_CSR_rdata ( CSR_R_Data ),
    .o_CSR_mepc  ( CSR_MEPC   ),
    .o_CSR_mtvec ( CSR_MTVEC_unused )
  );

  // ALU/CSR 结果多路选择器
  mux2 u_mux_dram_data1 (
    .sel        ( IDEX_csr_en ),
    .data0_in   ( ALU_result ),
    .data1_in   ( CSR_R_Data ),
    .data_out   ( ALU_result1 )
  );

  // EX/MEM 流水线寄存器
  EXMEM u_ex_mem (
    .i_EXMEM_clk        ( sys_clk ),
    .i_EXMEM_rst_n      ( sys_rst_n ),
    .i_EXMEM_stall      ( exmem_stall ),
    .i_EXMEM_flush      ( insert_exmem_bubble ),
    .i_EXMEM_wb_en      ( IDEX_wb_en ),
    .i_EXMEM_wb_L       ( IDEX_wb_L ),
    .i_EXMEM_mem_ren    ( IDEX_mem_ren ),
    .i_EXMEM_mem_wen    ( IDEX_mem_wen ),
    .i_EXMEM_mem_type   ( IDEX_mem_type ),
    .i_EXMEM_rd_addr    ( IDEX_inst[11:7] ),
    .i_EXMEM_rs2_addr   ( IDEX_inst[24:20] ),
    .i_EXMEM_alu_result ( ALU_result1 ),
    .i_EXMEM_rs2_data   ( forwardB_rs2_ex ),
    .o_EXMEM_wb_en      ( EXMEM_wb_en ),
    .o_EXMEM_wb_L       ( EXMEM_wb_L ),
    .o_EXMEM_mem_ren    ( EXMEM_mem_ren ),
    .o_EXMEM_mem_wen    ( EXMEM_mem_wen ),
    .o_EXMEM_mem_type   ( EXMEM_mem_type ),
    .o_EXMEM_rd_addr    ( EXMEM_rd_addr ),
    .o_EXMEM_rs2_addr   ( EXMEM_rs2_addr ),
    .o_EXMEM_alu_result ( EXMEM_alu_result ),
    .o_EXMEM_rs2_data   ( EXMEM_rs2_data )
  );

  // -------------------------- MEM 阶段模块 --------------------------
  // Forward 写数据多路选择器
  mux2 u_mux_dram_data (
    .sel        ( forwardC ),
    // Store data 在 MEM 阶段才真正被 DCache 使用。
    // 不再使用可能过期的 EXMEM_rs2_data，而是按 EXMEM_rs2_addr 实时读取 Regfile。
    .data0_in   ( Regfile_mem_rs2_data ),
    .data1_in   ( WB_rd_data ),
    .data_out   ( mem_write_data )
  );

  // STU 写数据预对齐与掩码生成
  STU u_stu_aligner (
    .i_mem_wen      ( safe_mem_wen ),
    .i_mem_type     ( EXMEM_mem_type ),
`ifdef XLEN_IS_64
    .i_mem_addr_lsb ( EXMEM_alu_result[2:0] ),
`else
    .i_mem_addr_lsb ( EXMEM_alu_result[1:0] ),
`endif
    .i_write_data   ( mem_write_data ),
    .o_dcache_data  ( dcache_wr_data_aligned ),
    .o_dcache_strb  ( dcache_wr_strb )
  );

  // DCache 数据缓存
  DCache #(
    .DATA_W ( `XLEN ),
    .ADDR_W ( `PADDR_WIDTH )
  ) u_dcache (
    .i_DCache_clk           ( sys_clk ),
    .i_DCache_rst_n        ( sys_rst_n ),
    .i_DCache_cpu_req        ( safe_mem_ren ),
    .i_DCache_cpu_addr   ( EXMEM_alu_result[`PADDR_WIDTH-1:0] ),
    .o_DCache_cpu_valid  ( dcache_req_valid ),
    .o_DCache_cpu_rdata   ( dcache_rdata_out ),
    .i_DCache_cpu_wr_en      ( safe_mem_wen ),
    .i_DCache_cpu_wdata    ( dcache_wr_data_aligned ),
    .i_DCache_cpu_wr_strb    ( dcache_wr_strb ),
    .o_DCache_busy           ( dcache_busy ),
    .o_DCache_ar_valid ( d_ar_valid ), .o_DCache_r_ready ( d_r_ready ), .o_DCache_ar_addr ( d_ar_addr ),
    .i_DCache_ar_ready ( d_ar_ready ), .i_DCache_r_valid ( d_r_valid ), .i_DCache_r_data  ( d_r_data  ),
    .o_DCache_aw_valid ( d_aw_valid ), .o_DCache_aw_addr ( d_aw_addr ), .o_DCache_w_valid ( d_w_valid ),
    .o_DCache_w_data   ( d_w_data   ), .o_DCache_w_strb  ( d_w_strb  ), .o_DCache_b_ready ( d_b_ready ),
    .i_DCache_aw_ready ( d_aw_ready ), .i_DCache_w_ready ( d_w_ready ), .i_DCache_b_valid ( d_b_valid )
  );

  // LDU 读数据截取与符号/零扩展
  LDU u_ldu_formatter (
    .i_mem_type     ( EXMEM_mem_type ),
`ifdef XLEN_IS_64
    .i_mem_addr_lsb ( EXMEM_alu_result[2:0] ),
`else
    .i_mem_addr_lsb ( EXMEM_alu_result[1:0] ),
`endif
    .i_cache_data   ( dcache_rdata_out ),
    .o_load_data    ( formatted_load_data )
  );

  // DCache SRAM 桥接器
  dcache_sram_bridge u_dcache_bridge (
    .i_dcache_bridge_clk         ( sys_clk ),
    .i_dcache_bridge_rst_n       ( sys_rst_n ),
    .i_dcache_bridge_ar_valid    ( d_ar_valid ), .o_dcache_bridge_ar_ready ( d_ar_ready ), .i_dcache_bridge_ar_addr ( d_ar_addr ),
    .o_dcache_bridge_r_valid     ( d_r_valid ), .i_dcache_bridge_r_ready  ( d_r_ready ), .o_dcache_bridge_r_data  ( d_r_data ),
    .i_dcache_bridge_aw_valid    ( d_aw_valid ), .o_dcache_bridge_aw_ready ( d_aw_ready ), .i_dcache_bridge_aw_addr ( d_aw_addr ),
    .i_dcache_bridge_w_valid     ( d_w_valid ), .o_dcache_bridge_w_ready  ( d_w_ready ), .i_dcache_bridge_w_data  ( d_w_data ), .i_dcache_bridge_w_strb ( d_w_strb ),
    .o_dcache_bridge_b_valid     ( d_b_valid ), .i_dcache_bridge_b_ready  ( d_b_ready ),
    .o_dcache_bridge_dram_rd_en  ( d_sram_rd_en ),
    .o_dcache_bridge_dram_wr_en  ( d_sram_wr_en ),
    .o_dcache_bridge_dram_mem_op ( d_sram_mem_op ),
    .o_dcache_bridge_dram_addr   ( d_sram_addr ),
    .o_dcache_bridge_dram_wdata  ( d_sram_wdata ),
    .i_dcache_bridge_dram_rdata  ( d_sram_rdata )
  );

  // 数据存储器
  wrap_dram u_wrap_dram (
    .i_Dram_clk     ( sys_clk ),
    .i_Dram_rst_n   ( sys_rst_n ),
    .i_Dram_wr_en   ( d_sram_wr_en ),
    .i_Dram_rd_en   ( d_sram_rd_en ),
    .i_Dram_mem_op  ( d_sram_mem_op ),
    .i_Dram_addr    ( d_sram_addr ),
    .i_Dram_wdata   ( d_sram_wdata ),
    .o_Dram_rdata   ( d_sram_rdata )
  );

  // MEM/WB 流水线寄存器
  MEMWB u_memwb (
    .i_MEMWB_clk         ( sys_clk ),
    .i_MEMWB_rst_n       ( sys_rst_n ),
    .i_MEMWB_stall       ( final_memwb_stall ),
    .i_MEMWB_wb_en       ( EXMEM_wb_en ),
    .i_MEMWB_wb_L        ( EXMEM_wb_L ),
    .i_MEMWB_DCache_data ( Dram_rdata ),
    .i_MEMWB_alu_result  ( EXMEM_alu_result ),
    .i_MEMWB_rd_addr     ( EXMEM_rd_addr ),
    .o_MEMWB_wb_en       ( MEMWB_wb_en ),
    .o_MEMWB_wb_L        ( MEMWB_wb_L ),
    .o_MEMWB_DCache_data ( MEMWB_DCache_data ),
    .o_MEMWB_alu_result  ( MEMWB_alu_result ),
    .o_MEMWB_rd_addr     ( MEMWB_rd_addr )
  );

  // -------------------------- WB 阶段模块 --------------------------
  // 写回源选择多路选择器
  mux2 u_mux_mem2reg (
    .sel        ( MEMWB_wb_L        ),
    .data0_in   ( MEMWB_alu_result  ),
    .data1_in   ( MEMWB_DCache_data ),
    .data_out   ( WB_rd_data        )
  );

  // -------------------------- Forward 前向单元 --------------------------
  Forward u_forward (
    .i_Forward_id_ex_rs1_addr    ( IDEX_inst[19:15] ),
    .i_Forward_id_ex_rs2_addr    ( IDEX_inst[24:20] ),
    .i_Forward_ex_mem_rs2_addr   ( EXMEM_rs2_addr ),
    .i_Forward_ex_mem_rd_addr    ( EXMEM_rd_addr ),
    .i_Forward_mem_wb_rd_addr    ( MEMWB_rd_addr ),
    .i_Forward_ex_mem_wb_en      ( EXMEM_wb_en ),
    .i_Forward_ex_mem_wb_L       ( EXMEM_wb_L ),
    .i_Forward_mem_wb_wb_en      ( MEMWB_wb_en ),
    .o_Forward_forwardA          ( forwardA ),
    .o_Forward_forwardB          ( forwardB ),
    .o_Forward_forwardC          ( forwardC )
  );

  // -------------------------- HazardDetect 冒险检测单元 --------------------------
  HazardDetect u_hazard (
    .i_HD_id_rs1_addr ( IFID_inst[19:15] ),
    .i_HD_id_rs2_addr ( IFID_inst[24:20] ),
    .i_HD_ex_rd_addr  ( IDEX_inst[11:7] ),
    .i_HD_ex_mem_ren  ( IDEX_mem_ren ),
    .o_HD_pc_stall    ( HD_pc_stall ),
    .o_HD_ifid_stall  ( HD_ifid_stall ),
    .o_HD_idex_flush  ( HD_idex_flush )
  );

  // 调试打印已关闭，保持仿真日志干净；如需追踪 store/WB，建议在 testbench 中单独 bind monitor。

endmodule
