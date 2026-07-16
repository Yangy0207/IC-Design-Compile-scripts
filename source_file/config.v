//=====================================================================
// Description:
//  CPU 顶层配置文件（用户可修改部分）
//  可选：RV32I/RV64I 位宽切换、M 扩展、Cache 使能与大小、分支预测参数等
//=====================================================================
`ifndef CONFIG_V
`define CONFIG_V

//===============================
// 1. 指令集架构选择（二选一）
//===============================
`define CPU_IS_RV32I
// `define CPU_IS_RV64I

//===============================
// 2. M 扩展（可选）
//===============================
`define CPU_IS_RV32M
// `define CPU_IS_RV64M

//===============================
// 3. 全局固定参数（可配置）
//===============================
`define PADDR_WIDTH         32
`define INST_WIDTH          32
`define CACHE_LINE_W        128
`define DRAM_ADDR           32

//===============================
// 4. 分支预测（BHT + BTB）配置
//===============================
`define BHT_PC_WIDTH        6
`define BTB_PC_WIDTH        6
`define BHT_SIZE            64
`define BTB_SIZE            64

//===============================
// 5. 指令缓存（ICache）配置
//===============================
`define CPU_HAS_ICACHE
`ifdef CPU_HAS_ICACHE
    `define ICACHE_ADDR_WIDTH   16        // 地址位宽（决定容量）
    `define ICACHE_DEPTH       256        // Cache 表项深度
`endif

//===============================
// 6. 数据缓存（DCache）配置
//===============================
`define CPU_HAS_DCACHE
`ifdef CPU_HAS_DCACHE
    `define DCACHE_ADDR_WIDTH      32     // 地址位宽
    `define DCACHE_WAY             2      // 路数
    `define DCACHE_SET_NUM         64     // 组数
    `define DCACHE_BLOCK_WORD_SIZE 8      // 每行字数
`endif

`endif // CONFIG_V