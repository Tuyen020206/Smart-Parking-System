`timescale 1ns/1ps
module tb_gate;
 reg clk=0;always #5 clk=~clk;
 reg rst=1,vehicle=0,ticket=1,opened=0,closed=1,passage=0,blocked=0,clear=1,cancel=0,recover=0;
 reg ready=0,auth=0;reg [63:0] auth_id=0;reg [3:0] auth_op=0;reg [7:0] auth_status=0;reg [15:0] auth_tag=0;
 wire valid,open_cmd,close_cmd,fault,pending,stop,tailgate_warn;wire [63:0] req_id;wire [3:0] req_op;
 wire [15:0] req_slot,req_data,req_tag,assigned,session;wire [2:0] state;
 gate_node_fsm #(0,0,80) dut(clk,rst,24'd1,vehicle,ticket,2'd0,16'd0,opened,closed,passage,blocked,clear,cancel,recover,
 valid,ready,req_id,req_op,req_slot,req_data,req_tag,auth,auth_id,auth_op,auth_status,16'd0,auth_tag,
 open_cmd,close_cmd,fault,state,assigned,session,pending,stop,tailgate_warn);
 integer testcase,fo,fm,cycle=0,accepts=0;reg [2047:0] path,marks,wave;
 reg [63:0] saved_id,pass_id;reg [15:0] saved_tag;
 request_monitor guard_request(clk,rst,valid,ready,{req_id,req_op,req_slot,req_data,req_tag});
 `include "tasks/gate_tasks.vh"
 always @(posedge clk)begin
  if(!rst&&valid&&ready)accepts=accepts+1;
  #2;cycle=cycle+1;
  if(!rst&&blocked&&close_cmd)$fatal(1,"unsafe close");
  $fdisplay(fo,"%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0h,%0d",cycle,state,vehicle,passage,blocked,open_cmd,close_cmd,pending,valid,ready,req_op,req_id,stop);
  if(cycle>2000)$fatal(1,"gate watchdog");
 end
 initial begin
  if(!$value$plusargs("CASE=%d",testcase))$fatal;
  if(!$value$plusargs("OUTPUT=%s",path))$fatal;
  if(!$value$plusargs("MARKS=%s",marks))$fatal;
  fo=$fopen(path,"w");fm=$fopen(marks,"w");
  $fdisplay(fo,"cycle,state,vehicle,passage,blocked,open,close,pending,valid,ready,op,id,stop");
  $fdisplay(fm,"milestone,state,open,close,pending");
  if($value$plusargs("WAVE=%s",wave))begin $dumpfile(wave);$dumpvars(0,tb_gate);end
  reset_system;milestone("recovered");
  case(testcase)
   1:begin
    grant;milestone("granted");opened_barrier;send_passage;milestone("passed");
    @(negedge clk);ready=1;tick;@(negedge clk);ready=0;closed=1;opened=0;tick;
    milestone("closed");cycles(5);expect_state(0);if(accepts!=2)$fatal(1,"held vehicle repeated");
   end
   2:begin request_entry;reply(1,saved_tag,saved_id,0);milestone("denied");expect_state(0);end
   3:begin
    request_entry;reply(0,saved_tag+1,saved_id,0);milestone("wrong_tag");expect_state(1);
    reply(0,saved_tag,saved_id+1,0);milestone("wrong_id");expect_state(1);
    reply(0,saved_tag,saved_id,0);milestone("correct");expect_state(2);
   end
   4:begin
    grant;opened_barrier;send_passage;pass_id=req_id;milestone("stalled_passage");
    cycles(8);if(!pending||req_id!=pass_id||req_op!=1)$fatal(1,"lost stalled passage");
    @(negedge clk);blocked=1;#1;if(close_cmd)$fatal(1,"interlock late");tick;
    milestone("obstacle");expect_state(2);
    @(negedge clk);blocked=0;tick;expect_state(3);tick;expect_state(4);
    @(negedge clk);ready=1;tick;@(negedge clk);ready=0;closed=1;tick;cycles(3);
    milestone("delivered_once");if(accepts!=2)$fatal(1,"passage repeated");
   end
   5:begin
    grant;opened_barrier;@(negedge clk);cancel=1;tick;while(!valid)tick;
    if(req_op!=2||!valid)$fatal(1,"cancel request");
    @(negedge clk);ready=1;pass_id=req_id;tick;@(negedge clk);ready=0;
    reply(0,saved_tag,pass_id,2);milestone("cancelled");expect_state(4);cycles(4);
    if(valid||accepts!=2)$fatal(1,"cancel repeated");
   end
   6:begin grant;cycles(85);milestone("opening_timeout");expect_state(5);end
   7:begin grant;opened_barrier;send_passage;cycles(85);milestone("closing_timeout");expect_state(5);end
   8:begin grant;@(negedge clk);rst=1;tick;milestone("reset_active");expect_state(5);end
   9:begin
    grant;opened_barrier;@(negedge clk);passage=1;cancel=1;tick;
    tick;milestone("passage_wins");if(!pending||req_op!=1)$fatal(1,"cancel over passage");
   end
   10:begin request_entry;cycles(85);milestone("authorization_timeout");expect_state(5);end
   11:begin
    grant;opened_barrier;@(negedge clk);clear=0;blocked=1;cancel=1;tick;
    while(!valid)tick;
    @(negedge clk);ready=1;pass_id=req_id;tick;@(negedge clk);ready=0;
    reply(0,saved_tag,pass_id,2);expect_state(3);
    @(negedge clk);blocked=0;clear=1;cycles(2);
    milestone("cancel_closes_after_clear");expect_state(4);
   end
   12:begin
    request_entry;reply(0,saved_tag,saved_id,15);milestone("wrong_opcode");expect_state(1);
    reply(0,saved_tag,saved_id,0);expect_state(2);
   end
   13:begin
    @(negedge clk);vehicle=1;tick;saved_id=req_id;saved_tag=req_tag;
    cycles(85);expect_state(5);
    if(!valid||req_id!=saved_id)$fatal(1,"stalled authorization lost on timeout");
    milestone("timeout_holds_request");
   end
   14:begin
    request_entry;cycles(85);expect_state(5);reply(0,saved_tag,saved_id,0);
    if(assigned!=0||open_cmd)$fatal(1,"late grant must be recorded without opening");
    @(negedge clk);cancel=1;vehicle=0;tick;while(!valid)tick;
    @(negedge clk);ready=1;pass_id=req_id;tick;@(negedge clk);ready=0;
    reply(0,saved_tag,pass_id,2);cycles(2);milestone("late_grant_cancelled");
    if(accepts!=2)$fatal(1,"orphan allocation not cancelled");
   end
   15:begin
    grant;opened_barrier;send_passage;while(!valid)tick;
    @(negedge clk);ready=1;pass_id=req_id;tick;@(negedge clk);ready=0;closed=1;vehicle=0;tick;
    @(negedge clk);vehicle=1;cycles(3);if(valid)$fatal(1,"new session before motion ACK");
    milestone("motion_ack_wait");reply(0,saved_tag,pass_id,1);cycles(2);
    if(!valid||req_op!=0)$fatal(1,"new session not resumed after ACK");
   end
   16:begin
    grant;opened_barrier;@(negedge clk);cancel=1;vehicle=0;tick;while(!valid)tick;
    @(negedge clk);ready=1;pass_id=req_id;tick;@(negedge clk);ready=0;
    reply(0,saved_tag,pass_id,2);expect_state(4);
    // Jam during closing: never assert close_limit, wait past timeout, verify it stays in FAULT.
    cycles(85);expect_state(5);
    cycles(40);expect_state(5);if(close_cmd)$fatal(1,"cancel_done looped back to CLOSING");
    milestone("cancel_jam_fault");
   end
   17:begin
    grant;opened_barrier;
    // Slow vehicle in WAIT_PASS (> TIMEOUT_CYCLES=80, < PASS_TIMEOUT_CYCLES=400).
    cycles(120);expect_state(3);
    send_passage;@(negedge clk);ready=1;pass_id=req_id;tick;@(negedge clk);ready=0;
    reply(0,saved_tag,pass_id,1);@(negedge clk);closed=1;opened=0;tick;
    expect_state(0);milestone("slow_pass_ok");
   end
   18:begin
    grant;opened_barrier;send_passage;@(negedge clk);ready=1;pass_id=req_id;tick;@(negedge clk);ready=0;
    reply(0,saved_tag,pass_id,1);expect_state(4);
    // 1st obstacle -> OPENING
    @(negedge clk);blocked=1;tick;expect_state(2);@(negedge clk);blocked=0;tick;expect_state(3);tick;expect_state(4);
    // 2nd obstacle -> OPENING
    @(negedge clk);blocked=1;tick;expect_state(2);@(negedge clk);blocked=0;tick;expect_state(3);tick;expect_state(4);
    // 3rd obstacle -> hits MAX_OBSTACLE_RETRIES=3 -> FAULT and raises barrier when !open_limit
    @(negedge clk);opened=0;blocked=1;tick;expect_state(5);
    if(close_cmd||!open_cmd)$fatal(1,"obstacle limit fault did not failsafe raise");
    milestone("obstacle_limit_fault");
   end
   19:begin
    grant;opened_barrier;send_passage;
    // Second vehicle tailgates while closing.
    @(negedge clk);passage=1;tick;@(negedge clk);passage=0;tick;
    if(!tailgate_warn)$fatal(1,"tailgate warning not asserted");
    milestone("tailgate_detected");
   end
  endcase
  @(negedge clk);$fclose(fo);$fclose(fm);$display("PASS gate case=%0d cycles=%0d",testcase,cycle);$finish;
 end
endmodule
