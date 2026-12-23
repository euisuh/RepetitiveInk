function [frame, marker] = textFrame(text)
    marker = '111100011010111001101001';
    payload = '';
    if ~isempty(text)
        payload = reshape(dec2bin(double(text(:)), 7).', 1, []);
    end
    body = [dec2bin(numel(text), 8) payload];

    % CRC-8, polynomial 0x07, initial value zero, bits most significant first.
    crc = uint8(0);
    for bit = body
        feedback = xor(bitget(crc, 8), bit == '1');
        crc = bitshift(crc, 1);
        if feedback
            crc = bitxor(crc, uint8(7));
        end
    end
    frame = [marker body dec2bin(crc, 8)];
end
