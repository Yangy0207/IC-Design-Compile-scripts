//=====================================================================
// Description: RV32I 指令 SRAM 封装层，128KB = 4 banks x 8192 x 32bit
//              每个物理 SRAM bank 的地址端口 A 为 13 bit，避免 15 bit
//              地址直接连接到 SRAM A 端口导致 SpyGlass W110。
//=====================================================================
`timescale 1ns/1ps
`include "defines.v"

module wrap_iram(
    input                     i_Iram_clk       ,
    input                     i_Iram_mem_rd    ,
    input  wire [16:2]        i_Iram_addr      ,  // 128KB word address: [16:15] bank, [14:2] bank内地址
    output [`INST_WIDTH-1 :0] o_Iram_rdata
);

//=================================================================================
// 128KB 指令 SRAM 组织
//=================================================================================
localparam integer SRAM_BANK_NUM        = 4;
localparam integer SRAM_BANK_ADDR_WIDTH = 13;
localparam integer SRAM_BANK_DEPTH      = 8192;

wire                        ram_cs;
wire    [`XLEN_MW-1:0]      ram_we;
wire    [`XLEN_MW-1:0]      ram_wen;
wire    [1:0]               ram_bank_sel;
reg     [1:0]               ram_bank_sel_r;
wire    [SRAM_BANK_ADDR_WIDTH-1:0] ram_addr;
wire    [`XLEN-1:0]         ram_wdata;
wire    [`XLEN-1:0]         ram_rdata;
wire    [SRAM_BANK_NUM-1:0] ram_bank_cs;

wire                        RAM_CLK;
wire    [SRAM_BANK_NUM-1:0] RAM_CEN;
wire    [SRAM_BANK_NUM-1:0] RAM_WEN;
wire    [8*`XLEN_MW-1:0]    RAM_BWEN;
wire    [SRAM_BANK_ADDR_WIDTH-1:0] RAM_ADDR;
wire    [`XLEN-1:0]         RAM_WDATA;
wire    [`XLEN-1:0]         RAM_RDATA_B0;
wire    [`XLEN-1:0]         RAM_RDATA_B1;
wire    [`XLEN-1:0]         RAM_RDATA_B2;
wire    [`XLEN-1:0]         RAM_RDATA_B3;

//=================================================================================
// 地址译码
//=================================================================================
assign ram_cs       = i_Iram_mem_rd;
assign ram_we       = {`XLEN_MW{1'b0}};   // I-RAM 只读
assign ram_wen      = ~ram_we;
assign ram_wdata    = {`XLEN{1'b0}};

assign ram_bank_sel = i_Iram_addr[16:15];
assign ram_addr     = i_Iram_addr[14:2];

assign ram_bank_cs[0] = ram_cs && (ram_bank_sel == 2'd0);
assign ram_bank_cs[1] = ram_cs && (ram_bank_sel == 2'd1);
assign ram_bank_cs[2] = ram_cs && (ram_bank_sel == 2'd2);
assign ram_bank_cs[3] = ram_cs && (ram_bank_sel == 2'd3);

// SRAM 通常为同步读，打一拍 bank_sel 用于返回数据选择。
always @(posedge i_Iram_clk) begin
    if (ram_cs) begin
        ram_bank_sel_r <= ram_bank_sel;
    end
end

assign ram_rdata = (ram_bank_sel_r == 2'd0) ? RAM_RDATA_B0 :
                   (ram_bank_sel_r == 2'd1) ? RAM_RDATA_B1 :
                   (ram_bank_sel_r == 2'd2) ? RAM_RDATA_B2 :
                                              RAM_RDATA_B3;

assign o_Iram_rdata = ram_rdata[`INST_WIDTH-1:0];

//=================================================================================
// FPGA 仿真环境
//=================================================================================
`ifdef FPGA_SYN

ram_bfm #(
    .DATA_WHITH ( `XLEN                 ),
    .DATA_SIZE  ( 8                     ),
    .ADDR_WHITH ( SRAM_BANK_ADDR_WIDTH  ),
    .RAM_DEPTH  ( SRAM_BANK_DEPTH       )
) u_ram_8192_32_bank0 (
    .clk   ( i_Iram_clk    ),
    .cs    ( ram_bank_cs[0]),
    .we    ( ram_we        ),
    .addr  ( ram_addr      ),
    .wdata ( ram_wdata     ),
    .rdata ( RAM_RDATA_B0  )
);

ram_bfm #(
    .DATA_WHITH ( `XLEN                 ),
    .DATA_SIZE  ( 8                     ),
    .ADDR_WHITH ( SRAM_BANK_ADDR_WIDTH  ),
    .RAM_DEPTH  ( SRAM_BANK_DEPTH       )
) u_ram_8192_32_bank1 (
    .clk   ( i_Iram_clk    ),
    .cs    ( ram_bank_cs[1]),
    .we    ( ram_we        ),
    .addr  ( ram_addr      ),
    .wdata ( ram_wdata     ),
    .rdata ( RAM_RDATA_B1  )
);

ram_bfm #(
    .DATA_WHITH ( `XLEN                 ),
    .DATA_SIZE  ( 8                     ),
    .ADDR_WHITH ( SRAM_BANK_ADDR_WIDTH  ),
    .RAM_DEPTH  ( SRAM_BANK_DEPTH       )
) u_ram_8192_32_bank2 (
    .clk   ( i_Iram_clk    ),
    .cs    ( ram_bank_cs[2]),
    .we    ( ram_we        ),
    .addr  ( ram_addr      ),
    .wdata ( ram_wdata     ),
    .rdata ( RAM_RDATA_B2  )
);

ram_bfm #(
    .DATA_WHITH ( `XLEN                 ),
    .DATA_SIZE  ( 8                     ),
    .ADDR_WHITH ( SRAM_BANK_ADDR_WIDTH  ),
    .RAM_DEPTH  ( SRAM_BANK_DEPTH       )
) u_ram_8192_32_bank3 (
    .clk   ( i_Iram_clk    ),
    .cs    ( ram_bank_cs[3]),
    .we    ( ram_we        ),
    .addr  ( ram_addr      ),
    .wdata ( ram_wdata     ),
    .rdata ( RAM_RDATA_B3  )
);

`else

//=================================================================================
// ASIC 流片环境：4 个 8192x32 SRAM bank 组成 128KB I-RAM
//=================================================================================
assign RAM_CLK   = i_Iram_clk;
assign #1 RAM_CEN   = ~ram_bank_cs;
assign #1 RAM_WEN   = {SRAM_BANK_NUM{&ram_wen}};
assign #1 RAM_ADDR  = ram_addr;
assign #1 RAM_WDATA = ram_wdata;

assign #1 RAM_BWEN = {
    {8{ram_wen[3]}}, {8{ram_wen[2]}}, {8{ram_wen[1]}}, {8{ram_wen[0]}}
};

S55NLLGSPH_X512Y16D32_BW u_ram_8192_32_bank0 (
    .CLK  ( RAM_CLK       ),
    .CEN  ( RAM_CEN[0]    ),
    .WEN  ( RAM_WEN[0]    ),
    .BWEN ( RAM_BWEN      ),
    .A    ( RAM_ADDR      ),
    .D    ( RAM_WDATA     ),
    .Q    ( RAM_RDATA_B0  )
);

S55NLLGSPH_X512Y16D32_BW u_ram_8192_32_bank1 (
    .CLK  ( RAM_CLK       ),
    .CEN  ( RAM_CEN[1]    ),
    .WEN  ( RAM_WEN[1]    ),
    .BWEN ( RAM_BWEN      ),
    .A    ( RAM_ADDR      ),
    .D    ( RAM_WDATA     ),
    .Q    ( RAM_RDATA_B1  )
);

S55NLLGSPH_X512Y16D32_BW u_ram_8192_32_bank2 (
    .CLK  ( RAM_CLK       ),
    .CEN  ( RAM_CEN[2]    ),
    .WEN  ( RAM_WEN[2]    ),
    .BWEN ( RAM_BWEN      ),
    .A    ( RAM_ADDR      ),
    .D    ( RAM_WDATA     ),
    .Q    ( RAM_RDATA_B2  )
);

S55NLLGSPH_X512Y16D32_BW u_ram_8192_32_bank3 (
    .CLK  ( RAM_CLK       ),
    .CEN  ( RAM_CEN[3]    ),
    .WEN  ( RAM_WEN[3]    ),
    .BWEN ( RAM_BWEN      ),
    .A    ( RAM_ADDR      ),
    .D    ( RAM_WDATA     ),
    .Q    ( RAM_RDATA_B3  )
);

`endif

endmodule
