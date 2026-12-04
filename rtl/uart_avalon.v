// UART (Hamming SEC-DED, oversampling 16x) + DMA, giao tiep Avalon-MM
// Reset: reset_n muc thap (dung chung chuan Avalon/Platform Designer)
module uart_avalon (
  input         clk, reset_n,

  // Avalon-MM slave (CSR)
  input  [2:0]  s_address,
  input         s_read,
  input         s_write,
  input  [31:0] s_writedata,
  output [31:0] s_readdata,

  // Avalon-MM master (DMA -> bo nho)
  output [31:0] m_address,
  output        m_read,
  output        m_write,
  output [31:0] m_writedata,
  output [3:0]  m_byteenable,
  input  [31:0] m_readdata,
  input         m_readdatavalid,
  input         m_waitrequest,

  output        irq,

  // chan UART
  input         rx_pin,
  output        tx_pin
);
  wire reset = ~reset_n;

  wire        uart_send, uart_receive;
  wire [7:0]  uart_send_data, uart_receive_data;
  wire        tx_full, tx_empty, rx_full, rx_empty, rx_sec, rx_ded;
  wire [2:0]  baud_rate_sel;

  uart_top u_uart (
    .clk(clk),
    .reset(reset),
    .baud_rate_sel(baud_rate_sel),
    .send_data(uart_send_data),
    .send(uart_send),
    .receive(uart_receive),
    .receive_data(uart_receive_data),
    .rx_pin(rx_pin),
    .tx_pin(tx_pin),
    .rx_sec(rx_sec),
    .rx_ded(rx_ded),
    .tx_full(tx_full),
    .rx_full(rx_full),
    .tx_empty(tx_empty),
    .rx_empty(rx_empty)
  );

  uart_dma u_dma (
    .clk(clk),
    .reset(reset),
    .s_address(s_address),
    .s_read(s_read),
    .s_write(s_write),
    .s_writedata(s_writedata),
    .s_readdata(s_readdata),
    .m_address(m_address),
    .m_read(m_read),
    .m_write(m_write),
    .m_writedata(m_writedata),
    .m_byteenable(m_byteenable),
    .m_readdata(m_readdata),
    .m_readdatavalid(m_readdatavalid),
    .m_waitrequest(m_waitrequest),
    .irq(irq),
    .uart_send(uart_send),
    .uart_send_data(uart_send_data),
    .uart_receive(uart_receive),
    .uart_receive_data(uart_receive_data),
    .tx_full(tx_full),
    .tx_empty(tx_empty),
    .rx_full(rx_full),
    .rx_empty(rx_empty),
    .rx_sec(rx_sec),
    .rx_ded(rx_ded),
    .baud_rate_sel(baud_rate_sel)
  );
endmodule
