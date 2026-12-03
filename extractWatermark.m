function extracted_watermark = extractWatermark(outputPath, length_of_watermark, marker)
    output_image = imread(outputPath);
    len_marker = length(marker);
    extracted_bit = '';
    extracted_watermark = '';

    wm_collection = cell(1, 100);
    potential_wm_index = 1;
    back_wm_collection = cell(1, 100);
    potential_back_wm_index = 1;
     
    wm_found = false;

    for row = 1:size(output_image, 1)
        for col = 1:size(output_image, 2)
            for colorChannel = 1:size(output_image, 3)
                % Get the value of the pixel
                pixel = output_image(row, col, colorChannel);
                length_wm = length(extracted_watermark);

                % If marker is found. Start extracting the watermark
                if wm_found
                    extracted_watermark = strcat(extracted_watermark, num2str(bitget(pixel, 1)));
                   
                    % Extracting watermark is completed. return.
                    if length_wm+1 >= length_of_watermark
                        return;
                    end

                % If marker is not found. Continue finding it.
                else
                    extracted_bit = strcat(extracted_bit, num2str(bitget(pixel, 1)));
                    % Check if we found the marker
                    if length(extracted_bit) > len_marker
                        potential_marker = extracted_bit(end-(len_marker-1):end);
                        if strcmp(potential_marker, marker)
                            back_wm_collection{potential_back_wm_index} = extracted_bit(1:end-len_marker);
                            potential_back_wm_index = potential_back_wm_index + 1;

                            extracted_bit = '';
                            wm_found = true;
                        end
                    end
                end
            end
        end
        
        % If row has changed reset the current process
        if wm_found
            wm_collection{potential_wm_index} = extracted_watermark;
            potential_wm_index = potential_wm_index + 1;

            extracted_watermark = '';
            wm_found = false;
        else
            extracted_bit = '';
        end
    end
    
    maxLength = 0;
    % Finding the longest watermark
    for i = 1:length(wm_collection)
        % Get the current string
        currentString = wm_collection{i};
        
        % Calculate length
        currentLength = length(currentString);
                        
        % Update if the current string is longer or has more occurrences
        if currentLength > maxLength || (currentLength == maxLength)
            maxLength = currentLength;
            extracted_watermark = currentString;
        end
    end
    
    maxLength = 0;
    potential_back_wm = '';

    % Finding the longest watermark from the front
    for i = 1:length(back_wm_collection)
        % Get the current string
        currentString = back_wm_collection{i};
        
        % Calculate length
        currentLength = length(currentString);

        % Update if the current string is longer or has more occurrences
        if currentLength > maxLength || (currentLength == maxLength)
            maxLength = currentLength;
            potential_back_wm = currentString;
        end
    end

    length_watermark = length(extracted_watermark);
    remainder = mod(length_watermark, 7);
    extracted_watermark = extracted_watermark(1:end-remainder);

    length_watermark = length(potential_back_wm);
    remainder = mod(length_watermark, 7);
    required_length = length_watermark-remainder;
    potential_back_wm = potential_back_wm(end-(required_length-1):end);

    extracted_watermark = strcat(extracted_watermark, potential_back_wm);
end
