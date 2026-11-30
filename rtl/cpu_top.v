`timescale 1ns / 1ps

module cpu_top #(
    parameter [31:0] RESET_PC = 32'h80000000,
    parameter BP_ENABLE = 1'b1
)(
    input clk,
    input rst,
    output imem_en,
    output [31:0] imem_addr,
    input [31:0] imem_rdata,
    output dmem_req_valid,
    input dmem_req_ready,
    output dmem_req_write,
    output [31:0] dmem_req_addr,
    output [31:0] dmem_req_wdata,
    output [3:0] dmem_req_wstrb,
    input dmem_resp_valid,
    output dmem_resp_ready,
    input [31:0] dmem_resp_rdata,
    input dmem_resp_err,
    output instr_access_fault,
    output instr_addr_fault,
    output data_misaligned,
    output data_access_fault,
    output [3:0] debug_led
    );

    reg [31:0] IF_pc;
    wire IF_pc_hold;
    wire [31:0] IF_pc_mux_out;
    wire [31:0] IF_pc_next;
    wire [31:0] IF_pc_plus4;
    wire IF_fetch_valid;
    wire IF_ID_enable;
    wire [31:0] IF_pred_next_pc;

    wire [5:0] IF_pred_index;
    wire [5:0] ID_pred_index;
    wire [5:0] EX_pred_index;
    wire IF_pred_taken;
    wire [31:0] IF_pred_target;
    wire IF_pred_redirect;
    wire ID_spec_taken;
    wire EX_spec_taken;
    wire [31:0] ID_pc_plus4;

    assign IF_pred_redirect = BP_ENABLE && IF_fetch_valid && IF_pred_taken && (IF_pred_target[1:0] == 2'b00);

    wire [31:0] ID_pc;
    wire [31:0] ID_instr;
    wire ID_valid;
    wire [6:0] ID_opcode;
    wire [4:0] ID_rd_addr;
    wire [4:0] ID_rs1_addr;
    wire [4:0] ID_rs2_addr;
    wire [2:0] ID_funct3;
    wire [6:0] ID_funct7;
    wire ID_reg_write;
    wire ID_mem_write;
    wire ID_mem_read;
    wire ID_branch;
    wire ID_jump;
    wire [1:0] ID_alu_a_src;
    wire [1:0] ID_alu_b_src;
    wire [1:0] ID_wb_src;
    wire [31:0] ID_immediate;
    wire [3:0] ID_alu_op;
    wire [31:0] ID_rs1_data;
    wire [31:0] ID_rs2_data;
    wire ID_EX_enable;
    wire ID_rs1_used;
    wire ID_rs2_used;

    wire [31:0] EX_branch_target;
    wire [31:0] EX_jump_target;
    wire EX_branch_taken;
    wire EX_jump_taken;
    wire [31:0] EX_pc;
    wire [31:0] EX_pc_plus4;
    wire [6:0] EX_opcode;
    wire [4:0] EX_rd_addr;
    wire [4:0] EX_rs1_addr;
    wire [4:0] EX_rs2_addr;
    wire [2:0] EX_funct3;
    wire [6:0] EX_funct7;
    wire EX_reg_write;
    wire EX_mem_write;
    wire EX_mem_read;
    wire EX_branch;
    wire EX_jump;
    wire [1:0] EX_alu_a_src;
    wire [1:0] EX_alu_b_src;
    wire [1:0] EX_wb_src;
    wire [31:0] EX_immediate;
    wire [31:0] EX_rs1_data;
    wire [31:0] EX_rs2_data;
    wire [3:0] EX_alu_op;
    wire [31:0] EX_alu_a_in;
    wire [31:0] EX_alu_b_in;
    wire [31:0] EX_alu_out;
    wire EX_valid;
    wire [31:0] EX_alu_m_result;
    wire EX_branch_target_aligned;
    wire EX_branch_mispredict;
    wire [31:0] EX_branch_recovery;
    wire EX_branch_recovery_redirect;
    wire EX_jump_target_aligned;

    assign EX_branch_target_aligned = (EX_branch_target[1:0] == 2'b00);
    assign EX_branch_mispredict = EX_valid && EX_branch && (EX_spec_taken != EX_branch_taken);
    assign EX_branch_recovery = EX_branch_taken ? EX_branch_target : EX_pc_plus4;

    wire EX_is_m_instr;
    wire EX_m_start;
    reg EX_m_started;
    wire EX_m_busy;
    wire EX_m_stall;
    wire EX_m_done;
    wire [31:0] EX_m_out;

    wire [31:0] MEM_pc_plus4;
    wire [31:0] MEM_alu_out;
    wire [31:0] MEM_rs2_data;
    wire [4:0] MEM_rd_addr;
    wire [2:0] MEM_funct3;
    wire MEM_reg_write;
    wire MEM_mem_write;
    wire MEM_mem_read;
    wire [1:0] MEM_wb_src;
    wire MEM_valid;
    wire [31:0] MEM_data_mem_out;
    wire [31:0] MEM_wb_data;
    wire MEM_ready;
    wire MEM_misaligned;
    wire MEM_access_fault;

    assign EX_branch_recovery_redirect = MEM_ready && EX_branch_mispredict && (!EX_branch_taken || EX_branch_target_aligned);
    assign EX_is_m_instr = (EX_valid && EX_opcode == 7'b0110011 && EX_funct7 == 7'b0000001);
    assign EX_m_start = EX_is_m_instr && !EX_m_started && !EX_m_busy && MEM_ready;
    assign EX_m_stall = EX_is_m_instr && !EX_m_done;

    wire [31:0] WB_data;
    wire WB_reg_write;
    wire [4:0] WB_rd_addr;
    wire WB_valid;
    wire WB_commit;

    wire EX_forward_a_mem;
    wire EX_forward_a_wb;
    wire EX_forward_b_mem;
    wire EX_forward_b_wb;
    wire [31:0] EX_forwarded_rs1_data;
    wire [31:0] EX_forwarded_rs2_data;
    wire ID_stall;
    wire EX_flush;
    wire EX_pipeline_flush;
    wire EX_jump_redirect;
    wire EX_instr_addr_fault;

    assign EX_jump_target_aligned = (EX_jump_target[1:0] == 2'b00);
    assign EX_jump_redirect = MEM_ready && EX_valid && EX_jump_taken && EX_jump_target_aligned;

    assign EX_instr_addr_fault = MEM_ready && EX_valid && ((EX_branch_taken && !EX_branch_target_aligned) || (EX_jump_taken && !EX_jump_target_aligned));

    assign WB_commit = !rst && WB_valid && MEM_ready;
    assign IF_ID_enable = MEM_ready && !EX_m_stall && !ID_stall;
    assign ID_EX_enable = MEM_ready && !EX_m_stall;
    assign EX_flush = MEM_ready && (EX_branch_mispredict || (EX_valid && EX_jump_taken));
    assign EX_pipeline_flush = EX_flush || EX_instr_addr_fault;
    assign instr_addr_fault = !rst && EX_instr_addr_fault;
    assign data_misaligned = !rst && MEM_ready && MEM_misaligned;
    assign data_access_fault = !rst && MEM_ready && MEM_access_fault;

    always @(posedge clk) begin
        if(rst) begin
            EX_m_started <= 1'b0;
        end

        else if(EX_m_done) begin
            EX_m_started <= 1'b0;
        end

        else if(EX_m_start) begin
            EX_m_started <= 1'b1;
        end
    end

    assign IF_pc_plus4 = IF_pc + 32'd4;
    assign IF_pred_next_pc = IF_pred_redirect ? IF_pred_target : IF_pc_plus4;
    assign IF_pc_mux_out = EX_jump_redirect ? EX_jump_target : EX_branch_recovery_redirect ? EX_branch_recovery : IF_pred_next_pc;
    assign IF_pc_hold = !EX_flush && !IF_ID_enable;
    assign IF_pc_next = IF_pc_hold ? IF_pc : IF_pc_mux_out;
    assign IF_fetch_valid = !rst && (IF_pc[1:0] == 2'b00);
    assign imem_en = !rst && IF_ID_enable;
    assign imem_addr = IF_pc;
    assign ID_instr = imem_rdata;
    assign instr_access_fault = 1'b0;

    always @(posedge clk) begin
        if(rst) begin
            IF_pc <= RESET_PC;
        end

        else begin
            IF_pc <= IF_pc_next;
        end
    end

    if_id_register if_id_register_(
        .clk(clk),
        .rst(rst),
        .if_id_enable(IF_ID_enable),
        .flush(EX_pipeline_flush),
        .valid_in(IF_fetch_valid),
        .pc_in(IF_pc),
        .pc_plus4_in(IF_pc_plus4),
        .spec_taken_in(IF_pred_redirect),
        .pred_index_in(IF_pred_index),
        .pc_out(ID_pc),
        .pc_plus4_out(ID_pc_plus4),
        .valid_out(ID_valid),
        .spec_taken_out(ID_spec_taken),
        .pred_index_out(ID_pred_index)
    );

    instr_field_extractor instr_field_extractor_(
        .instr(ID_instr),
        .opcode(ID_opcode),
        .rd_addr(ID_rd_addr),
        .rs1_addr(ID_rs1_addr),
        .rs2_addr(ID_rs2_addr),
        .funct3(ID_funct3),
        .funct7(ID_funct7)
    );

    decoder decoder_(
        .opcode(ID_opcode),
        .reg_write(ID_reg_write),
        .mem_write(ID_mem_write),
        .mem_read(ID_mem_read),
        .alu_a_src(ID_alu_a_src),
        .alu_b_src(ID_alu_b_src),
        .wb_src(ID_wb_src),
        .opcode_invalid(),
        .branch(ID_branch),
        .jump(ID_jump),
        .rs1_used(ID_rs1_used),
        .rs2_used(ID_rs2_used)
    );

    imm_gen imm_gen_(
        .instr(ID_instr),
        .immediate(ID_immediate)
    );

    alu_decoder alu_decoder_(
        .instr(ID_instr),
        .alu_op(ID_alu_op)
    );

    reg_file reg_file_(
        .clk(clk),
        .rst(rst),
        .write_en(WB_reg_write),
        .rs1_addr(ID_rs1_addr),
        .rs2_addr(ID_rs2_addr),
        .rd_addr(WB_rd_addr),
        .rs1_data(ID_rs1_data),
        .rs2_data(ID_rs2_data),
        .wb_data(WB_data),
        .valid(WB_commit)
    );

    id_ex_register id_ex_register_(
        .clk(clk),
        .rst(rst),
        .id_ex_enable(ID_EX_enable),
        .flush(EX_pipeline_flush),
        .valid_in(ID_stall ? 1'b0 : ID_valid),
        .pc_in(ID_pc),
        .pc_plus4_in(ID_pc_plus4),
        .opcode_in(ID_opcode),
        .rd_addr_in(ID_rd_addr),
        .rs1_addr_in(ID_rs1_addr),
        .rs2_addr_in(ID_rs2_addr),
        .funct3_in(ID_funct3),
        .funct7_in(ID_funct7),
        .immediate_in(ID_immediate),
        .rs1_data_in(ID_rs1_data),
        .rs2_data_in(ID_rs2_data),
        .alu_op_in(ID_alu_op),
        .reg_write_in(ID_reg_write),
        .mem_write_in(ID_mem_write),
        .mem_read_in(ID_mem_read),
        .branch_in(ID_branch),
        .jump_in(ID_jump),
        .alu_a_src_in(ID_alu_a_src),
        .alu_b_src_in(ID_alu_b_src),
        .wb_src_in(ID_wb_src),
        .spec_taken_in(ID_spec_taken),
        .pred_index_in(ID_pred_index),
        .valid_out(EX_valid),
        .pc_out(EX_pc),
        .pc_plus4_out(EX_pc_plus4),
        .opcode_out(EX_opcode),
        .rd_addr_out(EX_rd_addr),
        .rs1_addr_out(EX_rs1_addr),
        .rs2_addr_out(EX_rs2_addr),
        .funct3_out(EX_funct3),
        .funct7_out(EX_funct7),
        .immediate_out(EX_immediate),
        .rs1_data_out(EX_rs1_data),
        .rs2_data_out(EX_rs2_data),
        .alu_op_out(EX_alu_op),
        .reg_write_out(EX_reg_write),
        .mem_write_out(EX_mem_write),
        .mem_read_out(EX_mem_read),
        .branch_out(EX_branch),
        .jump_out(EX_jump),
        .alu_a_src_out(EX_alu_a_src),
        .alu_b_src_out(EX_alu_b_src),
        .wb_src_out(EX_wb_src),
        .spec_taken_out(EX_spec_taken),
        .pred_index_out(EX_pred_index)
    );

    alu_mux alu_mux_(
        .rs1_data(EX_forwarded_rs1_data),
        .rs2_data(EX_forwarded_rs2_data),
        .pc(EX_pc),
        .immediate(EX_immediate),
        .alu_a_src(EX_alu_a_src),
        .alu_b_src(EX_alu_b_src),
        .alu_a_out(EX_alu_a_in),
        .alu_b_out(EX_alu_b_in)
    );

    alu alu_(
        .a(EX_alu_a_in),
        .b(EX_alu_b_in),
        .opcode(EX_alu_op),
        .result(EX_alu_out),
        .z()
    );

    branch_controller branch_controller_(
        .pc(EX_pc),
        .immediate(EX_immediate),
        .funct3(EX_funct3),
        .forwarded_rs1(EX_forwarded_rs1_data),
        .forwarded_rs2(EX_forwarded_rs2_data),
        .branch(EX_branch),
        .branch_target(EX_branch_target),
        .branch_taken(EX_branch_taken),
        .valid(EX_valid)
    );

    jump_controller jump_controller_(
        .pc(EX_pc),
        .immediate(EX_immediate),
        .opcode(EX_opcode),
        .jump(EX_jump),
        .rs1_data(EX_forwarded_rs1_data),
        .jump_target(EX_jump_target),
        .jump_taken(EX_jump_taken),
        .valid(EX_valid)
    );

    ex_mem_register ex_mem_register_(
        .clk(clk),
        .rst(rst),
        .ex_mem_enable(MEM_ready),
        .valid_in(EX_valid && !EX_m_stall && !EX_instr_addr_fault),
        .pc_plus4_in(EX_pc_plus4),
        .alu_result_in(EX_alu_m_result),
        .rs2_data_in(EX_forwarded_rs2_data),
        .rd_addr_in(EX_rd_addr),
        .funct3_in(EX_funct3),
        .reg_write_in(EX_reg_write),
        .mem_write_in(EX_mem_write),
        .mem_read_in(EX_mem_read),
        .wb_src_in(EX_wb_src),
        .valid_out(MEM_valid),
        .pc_plus4_out(MEM_pc_plus4),
        .alu_result_out(MEM_alu_out),
        .rs2_data_out(MEM_rs2_data),
        .rd_addr_out(MEM_rd_addr),
        .funct3_out(MEM_funct3),
        .reg_write_out(MEM_reg_write),
        .mem_read_out(MEM_mem_read),
        .mem_write_out(MEM_mem_write),
        .wb_src_out(MEM_wb_src)
    );

    wb_mux wb_mux_(
        .alu_result(MEM_alu_out),
        .pc_plus4(MEM_pc_plus4),
        .data_mem_out(MEM_data_mem_out),
        .wb_src(MEM_wb_src),
        .wb_data(MEM_wb_data)
    );

    mem_wb_register mem_wb_register_(
        .clk(clk),
        .rst(rst),
        .mem_wb_enable(MEM_ready),
        .valid_in(MEM_valid && !MEM_misaligned && !MEM_access_fault),
        .wb_data_in(MEM_wb_data),
        .rd_addr_in(MEM_rd_addr),
        .reg_write_in(MEM_reg_write),
        .valid_out(WB_valid),
        .wb_data_out(WB_data),
        .rd_addr_out(WB_rd_addr),
        .reg_write_out(WB_reg_write)
    );

    forwarding_controller forwarding_controller_(
        .EX_rs1_addr(EX_rs1_addr),
        .EX_rs2_addr(EX_rs2_addr),
        .MEM_valid(MEM_valid),
        .MEM_rd_addr(MEM_rd_addr),
        .MEM_reg_write(MEM_reg_write),
        .MEM_mem_read(MEM_mem_read),
        .WB_rd_addr(WB_rd_addr),
        .WB_reg_write(WB_reg_write),
        .WB_valid(WB_valid),
        .forward_a_mem(EX_forward_a_mem),
        .forward_a_wb(EX_forward_a_wb),
        .forward_b_mem(EX_forward_b_mem),
        .forward_b_wb(EX_forward_b_wb)
    );

    forwarding_mux forwarding_mux_(
        .forward_a_mem(EX_forward_a_mem),
        .forward_a_wb(EX_forward_a_wb),
        .forward_b_mem(EX_forward_b_mem),
        .forward_b_wb(EX_forward_b_wb),
        .EX_rs1_data(EX_rs1_data),
        .EX_rs2_data(EX_rs2_data),
        // Restore the old core's non-load MEM forwarding path.
        .MEM_alu_out(MEM_alu_out),
        .MEM_pc_plus4(MEM_pc_plus4),
        .MEM_wb_src(MEM_wb_src),
        .WB_data(WB_data),
        .forwarded_data_a(EX_forwarded_rs1_data),
        .forwarded_data_b(EX_forwarded_rs2_data)
    );

    stall_controller stall_controller_(
        .EX_valid(EX_valid),
        .EX_mem_read(EX_mem_read),
        .EX_rd_addr(EX_rd_addr),
        .ID_valid(ID_valid),
        .ID_rs1_addr(ID_rs1_addr),
        .ID_rs2_addr(ID_rs2_addr),
        .ID_rs1_used(ID_rs1_used),
        .ID_rs2_used(ID_rs2_used),
        .stall(ID_stall)
    );

    m_unit m_unit_(
        .clk(clk),
        .rst(rst),
        .start(EX_m_start),
        .a_in(EX_forwarded_rs1_data),
        .b_in(EX_forwarded_rs2_data),
        .funct3(EX_funct3),
        .result(EX_m_out),
        .done(EX_m_done),
        .busy(EX_m_busy)
    );

    alu_m_result_mux alu_m_result_mux_(
        .alu_out(EX_alu_out),
        .m_out(EX_m_out),
        .is_m_instr(EX_is_m_instr),
        .alu_m_result(EX_alu_m_result)
    );

    branch_predictor branch_predictor_(
        .clk(clk),
        .rst(rst),
        .IF_pc(IF_pc),
        .EX_pc(EX_pc),
        .EX_branch_target(EX_branch_target),
        .EX_pred_index(EX_pred_index),
        .EX_valid(BP_ENABLE && EX_valid && MEM_ready),
        .EX_branch(EX_branch),
        .EX_branch_taken(EX_branch_taken),
        .IF_pred_taken(IF_pred_taken),
        .IF_pred_target(IF_pred_target),
        .IF_pred_index(IF_pred_index)
    );

    load_store_unit load_store_unit_(
        .clk(clk),
        .rst(rst),
        .mem_valid(MEM_valid),
        .mem_read(MEM_mem_read),
        .mem_write(MEM_mem_write),
        .mem_funct3(MEM_funct3),
        .mem_addr(MEM_alu_out),
        .mem_store_data(MEM_rs2_data),
        .req_valid(dmem_req_valid),
        .req_ready(dmem_req_ready),
        .req_write(dmem_req_write),
        .req_addr(dmem_req_addr),
        .req_wdata(dmem_req_wdata),
        .req_wstrb(dmem_req_wstrb),
        .resp_valid(dmem_resp_valid),
        .resp_ready(dmem_resp_ready),
        .resp_rdata(dmem_resp_rdata),
        .resp_err(dmem_resp_err),
        .mem_ready(MEM_ready),
        .mem_load_result(MEM_data_mem_out),
        .mem_misaligned(MEM_misaligned),
        .mem_access_fault(MEM_access_fault)
    );

    assign debug_led[0] = ^IF_pc;
    assign debug_led[1] = ^ID_instr;
    assign debug_led[2] = ^WB_data;
    assign debug_led[3] = ^MEM_data_mem_out;

endmodule
