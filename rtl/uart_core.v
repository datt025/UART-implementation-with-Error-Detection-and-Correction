module uart_core (
  input clk, reset,
  input [15:0] baud_div,            // so chu ky clk giua 2 xung en_16x
  input [7:0] send_data,
  input send, receive,              // xung 1 chu ky clk
  output [7:0] receive_data,
  input rx_pin,                     // bit nhan
  output tx_pin,                    // bit gui
  output rx_sec, rx_ded,
  output tx_full, rx_full, tx_empty, rx_empty
);
  // Toan bo thiet ke chay tren clk. Cac khoi tan so 16x chi cap nhat khi en_16x = 1.
  wire en_16x;
  baudrate_generator inst0 (
    .clk(clk),
    .reset(reset),
    .baud_div(baud_div),
    .en_16x(en_16x)
  );

  // ======================= TX =======================
  // data_buffer -> hamming_encoder -> [pipeline reg] -> tx_fsm
  wire [7:0]  tx_fifo_out;
  wire [12:0] tx_encoded;
  reg  [12:0] tx_encoded_q;         // pipeline: encoder -> tx_fsm
  wire        tx_done;
  reg         tx_fsm_start;         // chay fsm khi co hang va tat khi chay xong
  reg         tx_fsm_start_d;       // tre 1 tick de khop voi tx_encoded_q
  wire        tx_start = tx_fsm_start & tx_fsm_start_d;  // chi bat fsm khi data da vao thanh ghi pipeline
  wire        tx_fifo_read = en_16x && (!tx_empty) && (!tx_fsm_start);  // 1 xung clk moi tick

  always @(posedge clk or posedge reset) begin
    if (reset)
      tx_fsm_start <= 1'b0;
    else if (en_16x) begin
      if (tx_done)
        tx_fsm_start <= 1'b0;
      else if (!tx_empty)
        tx_fsm_start <= 1'b1;
    end
  end

  always @(posedge clk or posedge reset) begin
    if (reset) begin
      tx_fsm_start_d <= 1'b0;
      tx_encoded_q   <= 13'd0;
    end
    else if (en_16x) begin
      tx_fsm_start_d <= tx_fsm_start;
      tx_encoded_q   <= tx_encoded;
    end
  end

  data_buffer tx_fifo (
    .clk(clk),
    .rs(reset),
    .w_en(send),
    .r_en(tx_fifo_read),
    .in(send_data),
    .out(tx_fifo_out),
    .full(tx_full),
    .empty(tx_empty)
  );
  hamming_encoder inst_enc (
    .d(tx_fifo_out),
    .encoded_data(tx_encoded)
  );
  tx_fsm inst_tx_fsm (
    .clk(clk),
    .en_16x(en_16x),
    .reset(reset),
    .tx_start(tx_start),
    .data_in(tx_encoded_q),
    .data_out(tx_pin),
    .done(tx_done)
  );

  // ======================= RX =======================
  // rx_pin -> dong bo 2 FF -> oversampling_filter -> [pipeline reg] -> rx_fsm -> [pipeline reg] -> hamming_decoder -> data_buffer
  reg         rx_s1, rx_s2;         // dong bo rx_pin (bat dong bo voi clk)
  wire [3:0]  rx_tick;
  wire        rx_voted_bit;
  reg         rx_voted_bit_q;       // pipeline: oversampling -> rx_fsm
  wire [12:0] rx_frame;
  reg  [12:0] rx_frame_q;           // pipeline: rx_fsm -> decoder
  wire        rx_done;
  wire [7:0]  rx_decoded;
  wire        raw_sec, raw_ded;
  reg         reg_sec, reg_ded;     // co chot loi

  always @(posedge clk or posedge reset) begin
    if (reset) begin
      rx_s1 <= 1'b1;
      rx_s2 <= 1'b1;
    end
    else begin
      rx_s1 <= rx_pin;
      rx_s2 <= rx_s1;
    end
  end

  oversampling_filter inst_ovs (
    .clk(clk),
    .en_16x(en_16x),
    .reset(reset),
    .data_in(rx_s2),
    .tick(rx_tick),
    .voted_bit(rx_voted_bit)
  );

  always @(posedge clk or posedge reset) begin
    if (reset) begin
      rx_voted_bit_q <= 1'b1;       // idle = muc 1, trung gia tri reset cua oversampling_filter
      rx_frame_q     <= 13'd0;
    end
    else if (en_16x) begin
      rx_voted_bit_q <= rx_voted_bit;
      rx_frame_q     <= rx_frame;
    end
  end

  rx_fsm inst_rx_fsm (
    .clk(clk),
    .en_16x(en_16x),
    .reset(reset),
    .data_in(rx_s2),
    .voted_bit(rx_voted_bit_q),
    .tick(rx_tick),
    .rx_frame(rx_frame),
    .done(rx_done)
  );
  hamming_decoder inst_dec (
    .data_in(rx_frame_q),
    .data_out(rx_decoded),
    .error_sec(raw_sec),
    .error_ded(raw_ded)
  );
  data_buffer rx_fifo (
    .clk(clk),
    .rs(reset),
    .w_en(en_16x & rx_done),        // rx_done keo dai nhieu clk, chi ghi 1 lan moi tick
    .r_en(receive),
    .in(rx_decoded),
    .out(receive_data),
    .full(rx_full),
    .empty(rx_empty)
  );

  always @(posedge clk or posedge reset) begin  // fsm chay xong thi moi chot co loi
    if (reset) begin
      reg_sec <= 1'b0;
      reg_ded <= 1'b0;
    end
    else if (en_16x && rx_done) begin
      reg_sec <= raw_sec;
      reg_ded <= raw_ded;
    end
  end
  assign rx_sec = reg_sec;
  assign rx_ded = reg_ded;
endmodule
